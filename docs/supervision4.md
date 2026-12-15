# Recette indépendante des avis et des indicateurs nationaux

Les contrôles passent par les routes HTTP de Django avec des comptes de démonstration distincts et de vraies transactions PostgreSQL. La famille témoin effectue une nouvelle recherche à chaque étape. Elle vérifie la fiche visible par les autres familles, y compris le compteur de notes.

| Priorité | Périmètre | Preuve attendue dans `core.test_supervision4` |
|---|---|---|
| P0 | F37, authenticité | `test_review_requires_valid_completed_lesson` et `test_rating_validation_and_uniqueness` vérifient que seul le parent concerné évalue une séance terminée une seule fois, par un entier de 1 à 5. |
| P0 | F41, retrait | `test_review_report_scope_and_confidentiality` vérifie le rôle, le professeur concerné, le motif obligatoire et le retrait immédiat du texte et de la note publique. |
| P0 | Continuité | `test_review_quarantine_survives_staff_outage` désactive l’assistance. L’avis reste retiré pendant la panne puis lors de sa réattribution par `assign_reviews`. |
| P0 | Accès aux dossiers | `test_second_moderator_cannot_handle_case` vérifie qu’un agent non affecté ne peut ni consulter la file d’un collègue ni statuer sur son dossier. |
| P0 | Recours | `test_review_appeal_preserves_lesson_and_private_text` suit le masquage, le réexamen et le rétablissement. Une décision périmée et un nouveau recours échouent. La séance reste terminée. Les textes privés sont absents du journal administratif. |
| P0 | Indicateurs | `test_education_is_admin_only` vérifie le refus sans session et pour les rôles parent, professeur, assistance et vérification. |
| P1 | Provenance | `test_education_aggregates_only` contrôle le pays CIV, les liens HTTPS Banque mondiale, la dernière observation, l’unicité des années et l’absence des identifiants de la séance témoin. |

## Reproduction depuis apps/services/api

Validation sur la base de test isolée avec la migration 0006 appliquée. Les 19 tests ont réussi, dont les huit contrôles indépendants ci-dessus.

```sh
DB_NAME=minprof_sup4 MINPROF_ENV=test /workspace/.venv/bin/python manage.py test core.test_supervision4 core.test_moderation core.test_education_data --noinput
```

## Limites et décisions avant exploitation

- La reprise automatique est branchée au traitement périodique. Avant ouverture au public, surveiller l’ancienneté des dossiers sans agent. Une mise en quarantaine sans délai de traitement peut pénaliser durablement un avis légitime. Le recours peut revenir au même agent.
- Le formulaire rappelle désormais de ne pas citer d’enfant, d’école ou de coordonnées. Vérifier la compréhension de cet avertissement sur le terrain. Le retrait ne protège pas les informations déjà lues ou copiées. Le professeur conserve la note numérique dans son historique personnel.
- Les taux nationaux d’achèvement décrivent des années scolaires passées. Ils ne permettent ni de fixer un tarif local ni d’évaluer un enfant. Vérifier la date des observations et la provenance lors de chaque actualisation. Cette recette ne contacte pas la Banque mondiale.
