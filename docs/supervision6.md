# Contrôle indépendant des candidatures, profils et messages

Cette recette vérifie les décisions du serveur avec des sessions distinctes et des données fictives. Les huit scénarios de `core.test_supervision6` exercent les routes HTTP de Django sur PostgreSQL.

| Priorité | Contrôle | Critère de réussite |
|---|---|---|
| P0 · F08 | `test_draft_survives_reconnection_outside_public_profile` | L’enseignant retrouve ses données après reconnexion. Le parent ne peut pas lire ou modifier le brouillon. La fiche publique, le dossier de vérification, le compte d’un autre enseignant et le journal administratif n’exposent pas la présentation privée. |
| P0 · F08 | `test_incomplete_draft_cannot_enter_review` | L’enregistrement partiel est permis. Une transmission incomplète échoue avec HTTP 422. En l’absence de vérificateur, HTTP 503 conserve le brouillon complet et le profil antérieur. |
| P0 · F08 | `test_only_exact_current_draft_can_be_submitted` | Une version ancienne ou un contenu divergent échoue avec HTTP 409. La transmission exacte supprime le contenu du brouillon, confie le dossier au vérificateur et retire l’enseignant des recherches jusqu’à validation. |
| P0 · F10 | `test_public_profile_is_minimal_and_limited_to_selected_session` | Seule la session de recherche accède à la fiche. Prénom et initiale suffisent dans les résultats, le profil et la demande. Le blocage ferme l’accès à la fiche. Les badges de démonstration signalent la simulation. |
| P0 · F12 | `test_offer_preview_is_not_a_publication` | Le parent ne peut pas prévisualiser une modification. Un rayon nul est refusé. L’aperçu à 5 102 F CFA pour 90 minutes conserve les offres et le devis public à 5 000 F CFA. |
| P0 · F28 | `test_recipient_report_immediately_hides_text_and_protects_reason` | La lecture est tracée. Un tiers ne peut ni lire ni signaler le message. Un signalement valide masque le texte des deux côtés et limite le motif à l’assistance affectée. |
| P0 · F41 | `test_message_appeal_restores_only_after_staff_decision` | La décision périmée échoue. Le message reste masqué pendant le recours. Seule une décision favorable le rétablit. Le motif, les précisions, le contenu et la décision restent hors du journal administratif. |
| P0 · F28 et F41 | `test_block_cannot_be_bypassed_using_message_appeal` | L’auteur conserve un accès au dossier de recours limité à l’identifiant, l’état, la version et la décision. Après rétablissement du message par l’assistance, les deux participants restent privés de lecture et d’envoi. La séance reste en revue. |

## Reproduction depuis apps/services/api

Les 18 tests ont réussi sur la base isolée, dont les huit contrôles indépendants ci-dessus.

```sh
DB_NAME=minprof_sup6 MINPROF_ENV=test /workspace/.venv/bin/python manage.py test core.test_supervision6 core.test_profiles core.test_message_cases --noinput
```

## Réserves

La reconnexion vérifie la reprise après un enregistrement serveur réussi. Une coupure avant transmission des dernières frappes demande un essai sur le client mobile. Le contrôle du nom ne supprime pas les coordonnées saisies librement dans une présentation. La vérification humaine doit traiter ce cas. Les badges des comptes fictifs ne prouvent aucune qualification réelle. Le retrait d’un message déjà lu ne peut pas effacer une copie conservée sur un téléphone.

## Validation complémentaire de l’intégration

Le contrôle F25 de `core.test_application_drafts` vérifie que seul le répétiteur peut refuser avec un motif prévu. Il constate la libération du créneau, la suppression du rappel et du point de rencontre, un seul événement pour le parent et la possibilité de réserver de nouveau. Ce contrôle fait partie des tests d’intégration, en dehors des huit scénarios indépendants.

Sur la compilation Flutter Web, `tests/profile_web.py` ouvre la [fiche famille](profil.png) à 390 px, puis le [dossier enseignant](dossier.png) et l’[aperçu du tarif](apercu-offre.png) à 1 280 px. Il revient au formulaire sans publier. Les contrôles de messagerie reposent sur les tests de widgets et du serveur. Une recette sur téléphones physiques reste à faire.
