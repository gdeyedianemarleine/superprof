# Contrôle indépendant des agendas, créneaux et consentements

La recette utilise les comptes fictifs du pilote et les routes HTTP de Django sur PostgreSQL. Elle couvre la partie serveur des critères F04, F13 et F22.

| Priorité | Contrôle | Résultat attendu dans `core.test_supervision5` |
|---|---|---|
| P0 · F04 | Historique et retrait | `test_consent_choices_are_separate_and_account_scoped` relit les choix sur un autre appareil. L’historique fournit finalité, date, version et accord. Le retrait commercial préserve la présence. Le retrait GPS arrête la présence, bloque sa reprise et conserve la planification. Le compte témoin garde son propre historique. |
| P0 · F04 | Choix invalide | `test_invalid_consent_does_not_change_history` rejette une finalité inconnue et les valeurs non booléennes sans ajout au registre. |
| P0 · F13 | Deux appareils | `test_two_devices_cannot_overwrite_each_other` vérifie la fusion de plages adjacentes, le refus d’une version périmée puis l’enregistrement après relecture. |
| P0 · F13 | Validation | `test_invalid_calendar_rejected_as_a_whole` interdit l’écriture au parent et vérifie que les saisies invalides, dont les chevauchements et les dates impossibles, laissent l’agenda et sa version intacts. |
| P0 · F22 | Accès | `test_slots_limited_to_search_session_and_lifetime` refuse l’autre famille, la seconde session du même parent, le professeur, l’offre invalide et la recherche expirée. |
| P0 · F22 | Minimisation | `test_slots_week_bounded_and_private` exige au plus trois suggestions par jour sur sept dates, en ordre chronologique UTC. La réponse ne contient ni agenda brut ni position. La consultation ne réserve rien. |
| P0 · F13 et F22 | Parcours planifié | `test_planning_without_gps_respects_exceptions_and_requotes` ferme une journée par exception et conserve un seul créneau de 90 minutes. Une nouvelle recherche confirme l’offre et le devis à 5 000 F CFA. Si l’enseignant ferme ensuite l’agenda, la demande échoue sans créer de réservation. |

## Reproduction depuis apps/services/api

Les 10 tests ont réussi sur la base isolée, dont sept contrôles indépendants et les trois contrôles du module de suggestions. Le test complémentaire de concurrence simultanée figure dans `core.test_schedule.ScheduleTests.test_concurrent_calendar_edit`.

```sh
DB_NAME=minprof_sup5 MINPROF_ENV=test /workspace/.venv/bin/python manage.py test core.test_supervision5 core.test_slots --noinput
```

## Limites

Les suggestions sont indicatives. Elles peuvent changer avant la réservation. Les contrôles API ne vérifient ni le retour au niveau de zoom et de défilement de F22, ni les autorisations matérielles du téléphone. L’historique des consentements prouve les choix enregistrés. Les [libellés de cette itération](consentements-v1.md) sont conservés. L’association de chaque décision antérieure à une notice précise reste à fiabiliser.

## Vérifications finales de l’intégration

Sur la compilation Web finale, le [test Chromium](../tests/schedule_web.py) a chargé les [suggestions du parent](creneaux.png) à 390 px et sélectionné une heure. La nouvelle recherche a renvoyé le même identifiant d’offre et l’heure choisie. Aucune requête de création de devis ou de réservation n’a été émise. Le test a ensuite ouvert [l’éditeur enseignant](agenda.png) à 1 280 px dans une session distincte, sans modifier les horaires du pilote. Le script nécessite le simulateur et les données de démonstration avec une offre active de 90 minutes.
