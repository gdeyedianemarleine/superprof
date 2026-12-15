# Supervision indépendante · Itération 3

**Décision** — les contrôles F03, F40 et F42 passent dans l’environnement de test local. Le changement de numéro exige encore un prestataire réel et une validation de la procédure de récupération avant toute utilisation avec de vraies familles.

La revue compare les modifications à la base `2e1203e`. Les [six tests indépendants](../apps/services/api/core/test_supervision3.py) vérifient les réponses HTTP, les sessions, le cache, les événements, les réservations et les allocations. Les comptes, données scolaires, messages et repères sont fictifs. Le client de la [recette précédente](../apps/services/api/core/test_supervision.py) vérifie également la directive de cache `no-store`. Pour les essais de changement de numéro, deux sessions du même parent sont préparées en base sans envoi de code SMS.

## Résultats et preuves

| Exigence P0 | Contrôle indépendant | Résultat |
|---|---|---|
| F03 · Identité conservée | `test_phone_change_keeps_identity` | Le serveur refuse la validation depuis une autre session, normalise le numéro, conserve le foyer et la session initiatrice, révoque la seconde et supprime les anciens codes d’accès des deux numéros. Le rejeu est refusé. Un avis simulé est présent pour l’ancien contact. Aucun code ni numéro dans le résultat final ou les libellés audités inspectés. |
| F03 · Preuve double | `test_phone_requires_two_codes` | Une erreur sur chacun des deux codes, testée séparément, ne change ni le numéro ni les sessions. Les comptes de démonstration ne peuvent pas changer de numéro. |
| F03 · Conflit | `test_phone_conflict_after_challenge_is_atomic` | Si le numéro est enregistré par un autre compte entre la demande et la confirmation, le serveur retourne 409. Les deux comptes, le numéro initial et la seconde session restent intacts. Aucun avis de succès. |
| F40 · Continuité | `test_catalogue_preserves_confirmed_lesson` | Après désactivation, la matière sort du catalogue et des résultats d’une recherche existante. Le devis non envoyé ne permet plus de réserver. Une nouvelle offre est refusée. La réservation confirmée à 5 000 F reste identique, son allocation est maintenue. Une version obsolète échoue. La réactivation rétablit la visibilité. |
| F40 et F42 · Séparation | `test_staff_separation` | Parent, enseignant, vérificateur et assistance ne peuvent ni consulter le journal administratif ou le référentiel protégé ni basculer une matière. Le serveur refuse un état texte, une date impossible et un identifiant d’agent invalide. |
| F42 · Confidentialité | `test_staff_journal_is_minimal_and_filtered` | Le filtre combine date, agent et opération. Deux événements témoins d’un autre agent ou d’une autre date restent hors du résultat. Seuls l’horodatage, le pseudonyme d’agent et l’opération apparaissent sur chaque ligne. Un libellé libre, un numéro dans le nom d’un compte et la référence de ressource ne figurent pas dans la réponse. |

## Reproduction

Avec PostgreSQL/PostGIS et Redis locaux, depuis le dépôt. Les tests utilisent la base éphémère `test_minprof_sup3`. Éviter les exécutions simultanées sur ce nom.

```sh
cd apps/services/api
DB_NAME=minprof_sup3 MINPROF_ENV=test /workspace/.venv/bin/python manage.py test core.test_supervision3
DB_NAME=minprof_sup3 MINPROF_ENV=test /workspace/.venv/bin/python manage.py test core.test_supervision3 core.test_supervision core.test_operations
```

Première passe, **6 sur 6** en 4,562 s. Passe combinée, **20 sur 20** en 15,089 s, y compris les six précédents. Après correction du libellé du conflit de numéro, les six tests ont de nouveau réussi en 5,226 s, y compris la vérification du message « Numéro indisponible. ». Aucun problème détecté par le contrôle Django. Les trois tests complémentaires de [test_operations.py](../apps/services/api/core/test_operations.py) couvrent entre autres l’acceptation d’une demande déjà envoyée avant retrait de la matière. Les onze contrôles antérieurs confirment la continuité de la protection des séances, du suivi pédagogique et des flux géographiques sur cet échantillon.

## Limites de validation

- **Identité.** Dans [recovery.py](../apps/services/api/core/recovery.py), les deux codes sont retournés au même client de développement et l’avis est simulé dans Redis. Cette démonstration ne prouve pas la possession de deux lignes. Exiger deux canaux réels distincts et une procédure contrôlée de perte de l’ancienne ligne. La livraison SMS, les quotas en charge, la perte réseau et l’expiration en temps réel ne sont pas certifiés par cette passe.
- **Journal.** [operations.py](../apps/services/api/core/operations.py) limite la consultation aux opérations autorisées, avec 100 lignes au maximum et indicateur de troncature. La liste de sélection contient les identifiants techniques des agents. Le journal reste pseudonymisé. Valider les habilitations, la durée de conservation, la traçabilité des consultations et les besoins de pagination avant ouverture.
- **Catalogue.** [geo.py](../apps/services/api/core/geo.py) conserve le traitement des demandes précédemment émises. Le scénario de conflit de version est séquentiel. Une course réelle entre retrait de matière, création d’offre et émission d’un devis reste à mesurer.
- **Périmètre.** Relecture des interfaces Flutter et du contrat serveur. Les résultats ci-dessus concernent le serveur. Le contrôle complémentaire tests/admin_web.py a chargé le catalogue puis le journal dans Chromium à 360 px. Les tests sur téléphone, le lecteur d’écran et le traitement effectif par des agents humains exigent des preuves distinctes.
