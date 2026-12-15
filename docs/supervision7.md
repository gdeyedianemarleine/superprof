# Recette des recherches, annulations, absences et justificatifs

La recette indépendante exécute les routes HTTP de Django avec des comptes de démonstration et des transactions PostgreSQL. Les positions, textes et PDF sont fictifs.

| Priorité | Scénario dans `core.test_supervision7` | Résultat attendu |
|---|---|---|
| P0 · F16 | `test_unavailable_combination_fails_before_search_is_saved` | Une durée non enseignée, une classe ou une matière inconnue, une date passée ou des offres toutes désactivées renvoient HTTP 422 sans enregistrer de recherche. |
| P0 · F16 | `test_supported_but_unavailable_is_a_valid_empty_search` | Une combinaison enseignée dans un autre secteur produit une liste vide, dans les modes immédiat et planifié. |
| P0 · F17 | `test_combined_filters_never_relax_on_refresh` | Une offre à environ 3,3 km respecte un plafond de 5 000 F CFA, déplacement inclus. Rayon de 2 km, plafond de 4 999 F CFA ou langue différente excluent cette offre, même après actualisation. Un rayon expressément porté à 5 km la rend visible. |
| P0 · F35 | `test_parent_cancellation_at_request_stage` | Le parent peut annuler la demande en attente. Le professeur voit le rôle de l’auteur. Le motif personnel reste réservé au parent. |
| P0 · F35 | `test_teacher_cancellation_frees_slot_and_protects_private_reason` | Une famille tierce ne peut pas annuler. Après annulation motivée par le professeur, l’adresse devient inaccessible, les rappels disparaissent, le paiement reste inchangé et le même créneau peut être demandé à nouveau. |
| P0 · F36 | `test_absence_grace_period_and_private_reply` | Aucun constat à 14 min 59 s. À 15 minutes, un seul constat et une seule réponse de l’autre partie sont acceptés. Les textes ne circulent pas entre les deux adultes. Le blocage retire la rubrique d’absence. Aucun débit automatique. |
| P0 · F36 | `test_support_must_refresh_after_family_reply` | Le professeur déclare et le parent répond. L’agent reçoit les deux textes. Une décision sans version ou fondée sur la version antérieure à la réponse échoue. La décision à jour est visible des deux adultes. |
| P0 · F39 | `test_mandatory_checks_are_bound_to_assigned_verifier` | La publication nécessite deux consultations de pièces distinctes, les bons identifiants, une présentation contrôlée et un motif valide. L’ancien indicateur global de validation est insuffisant. |
| P0 · F39 | `test_replaced_document_requires_fresh_review` | Un nouveau diplôme invalide la version précédente du dossier. Le nouvel identifiant et sa lecture sont indispensables. |
| P0 · F39 | `test_verifier_cannot_inherit_another_agents_read_receipts` | Après réaffectation, l’ancien agent perd l’accès et le nouvel agent doit consulter les pièces lui-même. |

## Reproduction depuis apps/services/api

Les dix tests indépendants ont réussi sur la base isolée.

```sh
DB_NAME=minprof_sup7 MINPROF_ENV=test /workspace/.venv/bin/python manage.py test core.test_supervision7 --noinput
```

## Portée et réserves

Le serveur du pilote garde le paiement inchangé. Le formulaire Flutter de `booking.dart` annonce les frais de 0 F CFA avant confirmation. Le test d’interface correspondant figure dans `booking_absence_test.dart`. La présente recette serveur ne simule ni prélèvement ni remboursement auprès d’un opérateur.

La lecture enregistrée d’un PDF établit que le compte habilité a récupéré la pièce. Elle ne démontre ni sa compréhension ni l’authenticité du document. Les contrôles humains restent nécessaires.

## Contrôles complémentaires après l’audit

Deux tests supplémentaires de `core.test_ticket_assignment` vérifient le cas d’un dossier sans agent éligible, l’exclusion des participants, la disponibilité ultérieure d’un remplaçant, la désactivation d’un compte, le retrait du rôle d’assistance et la préservation des dossiers clôturés. La tâche périodique appelle `assign_tickets` toutes les trente secondes dans le pilote. Sans agent éligible, le dossier reste en attente.

Pour F18 et F21, les contrôles de `core.test_zones`, `discovery_test.dart` et `feed_test.dart` portent sur les zones, la sélection, la reprise d’une recherche et l’expiration. Aucun point GPS supplémentaire ne figure dans la réponse de recherche. Les distances restent indicatives.

## Validation Web

Dans Chromium, `tests/zones_web.py` a sélectionné et retiré le [secteur de Cocody à 390 px](selection-zone.png), puis ouvert un [dossier fictif à 1 120 px](verification.png). Les profils prévalidés du jeu de démonstration n’ont pas de justificatifs réels. La mention « Profil validé » associée à zéro pièce dans cette capture provient de ces données fictives. Aucun document réel et aucune décision n’ont été transmis. Le contrôle de dépôt et de validation repose sur les tests de l’API et des widgets Flutter.

Les scénarios `tests/profile_web.py` ont également réussi sur cette compilation. L’empreinte SHA-256 du JavaScript servi est identique à celle du fichier compilé. La première passe de 131 tests Django et la reprise ciblée de 25 tests après les derniers changements couvrent ensemble les 134 tests du projet. Les 66 tests Flutter ont réussi et l’analyse statique est sans anomalie.
