# Supervision indépendante de l’itération MINPROF

**Décision de recette** — les contrôles indépendants côté serveur passent sur données fictives. La démonstration peut se poursuivre. L’ouverture à des familles réelles reste conditionnée aux vérifications de sécurité, de terrain et de continuité ci-dessous.

Le [diagnostic initial](strategie/confiance.md) décrit la base `17f5c56`. Ce document couvre les changements relus dans le répertoire de travail depuis cette base. Les résultats locaux portent sur les scénarios cités, sans certification externe. Les tests de supervision s’appuient sur les comptes et la simulation de la démo. Ils disposent de leur propre client HTTP et WebSocket et contrôlent aussi les effets persistés dans PostgreSQL.

## Contrôles et décisions

Les méthodes citées sans préfixe sont dans [test_supervision.py](../apps/services/api/core/test_supervision.py), avec le préfixe `test_`. Les autres fichiers Python sont dans [core](../apps/services/api/core) et les tests de widgets dans [flutter/test](../apps/flutter/test).

| Module | Priorité | Preuve et verdict | Réserve ou contrôle suivant |
|---|---|---|---|
| Signalement et contact | P0 | **Réussi** · `block_cuts_contact_and_address` et `pair_protection`. Après lecture autorisée, le blocage ferme le rendez-vous, empêche l’annonce de retard et les messages, suspend aussi la seconde séance, supprime les rappels, crée un seul dossier et conserve uniquement l’allocation confirmée. | Une adresse déjà vue peut être mémorisée. Organiser un exercice avec responsable de permanence, agent indisponible et relais. |
| Clôture par l’assistance | P0 | **Réussi** · `support_closure_cannot_restore_contact`. Un enseignant ne clôture pas le dossier. Version obsolète refusée. Après décision de l’agent attribué, libération des allocations, effacement du point copié et du code, décision privée, contact et recherche toujours bloqués. `test_resolution.py` couvre aussi les suspensions et dossiers distincts. | Tester le traitement humain du recours et les délais. Une clôture ne rétablit pas le lien entre les adultes. |
| Vie privée, sessions et droits | P0 | **Réussi** · `privacy_is_personal`. Une session distincte peut être révoquée par son titulaire. Une demande d’export exige un code lié au compte et à la finalité. Le même code ne sert pas une seconde fois. Dossier visible par l’assistance attribuée. | L’essai valide la réception de la demande. La remise effective des données ou leur destruction doit encore être vérifiée. Supprimer l’accès de démonstration avant tout usage réel. |
| Géolocalisation et foyer | P0 | **Réussi** · `consent_withdrawal` et `landmark`. Un retrait GPS supprime le point, retire le profil de la recherche immédiate et empêche sa réactivation sans nouvel accord. Planification conservée. Incohérence quartier et repère refusée. Instructions absentes des favoris listés et résultats, accès croisé refusé. | Repères fictifs. Recette sur appareils, précision réelle des zones et risque d’inférence en faible densité à traiter. |
| Flux privés | P0 | **Réussi** · `private_stream`. Une recherche étrangère entraîne la fermeture 4403. Le premier instantané du propriétaire ne prolonge pas l’échéance et ne transmet aucun des champs privés contrôlés. `asgi.py` distingue expiration du flux et activité HTTP. | Vérifier les champs libres des avis et biographies. Un contrôle des noms de propriétés ne suffit pas à établir l’absence de contenu personnel. |
| Calendrier et verrouillage | P0 | **Réussi** · `utc_and_revalidation`. Un créneau à 13 h UTC+3 correspond à 10 h à Abidjan. Une chaîne de texte ne vaut pas accord booléen. Une exception d’agenda postérieure à la demande bloque la confirmation sans allocation réservée. Relecture des verrous séance, comptes, enfant et offre dans `lessons.py`, concurrence couverte par `tests.py` R09 et échéance par `test_booking_guards.py`. | Mesurer les attentes de verrou et les conflits simultanés entre suspension et réservation sous charge. |
| Devis et choix de l’enfant | P0 | **Réussi** · `objective_identity_and_minimisation`. Objectif de 160 caractères accepté, 161 refusé. Refus d’un enfant d’un autre foyer et d’une substitution entre enfants de même classe. Total 5 000 F. Identifiant, surnom et objectif absents de la demande initiale reçue par l’enseignant. Objectif visible après confirmation et absent des alertes. | Expliquer au parent le partage du texte et rappeler de ne pas y saisir d’adresse, d’école ou de donnée médicale. |
| Bilan et suivi à sept jours | Fonction pilote | **Réussi** · `opt_out_and_unique_result` et `opt_in_one_private_reminder`. Un exercice sans correction échoue. Le rappel exige un booléen. Avec accord, deux passages du traitement ne génèrent qu’un événement pour le parent. Sans accord, aucun rappel. À J+7 moins une seconde, réponse refusée. À J+7, seul le parent peut saisir un résultat valide, une fois. | L’horloge est simulée et la session renouvelée à J+7. Il s’agit d’une observation déclarée. Évaluer séparément l’apprentissage réel et les retours manquants. |
| Contrat API et migrations | P0 | **Réussi dans la suite serveur** · `test_contract.py` valide OpenAPI, permissions déclarées, paramètres de réservation et variantes de bilan. La création d’une base vierge applique les migrations de pédagogie et de confidentialité. | Tester les migrations depuis une copie de la version précédente et la cohérence du client mobile sur les deux plateformes. |
| Interface et fluidité | P0 | **Réussi sur widgets** · relecture de `explorer.dart`, `booking.dart`, `network.dart` et `feed.dart`. Journaux d’intégration consultés, 22 tests Flutter réussis et analyse sans anomalie. Couverture du prix et de l’action à 360 × 800, de l’objectif non transmis par défaut, du lieu sans GPS, de la reprise après coupure et du rappel désactivé par défaut. | Valider en intégration finale le branchement des écrans et les interactions réelles. Reste à mesurer sur téléphone partagé, lecteur d’écran et connexion intermittente. |

## Reproduction

Depuis le dépôt, avec PostgreSQL/PostGIS, Redis et les dépendances de développement disponibles localement. Réserver le nom de base au processus de QA. Django crée puis détruit sa base de test. Ne jamais viser une base de production.

```sh
cd apps/services/api
DB_NAME=minprof_qa MINPROF_ENV=test /workspace/.venv/bin/python manage.py test core.test_supervision
```

- Passage indépendant intermédiaire, 47 tests serveur réussis. Journal de la passe d’intégration consulté après ajout du contrôle de clôture, 48 tests serveur réussis en 42,016 s. Aucun problème signalé par Django.
- Dernier passage ciblé, 11 tests réussis en 6,497 s, aucune anomalie au contrôle Django. Les deux suites se recouvrent et leurs effectifs ne s’additionnent pas.
- Le premier montage de test à J+7 a rencontré la fin de session prévue. Le parcours de recette reconnecte désormais l’adulte au moment du suivi. Le contrôle WebSocket utilise des transactions réelles pour respecter la gestion des connexions de Channels.

## Conditions de sortie du mode fictif

1. **Exploitation et sécurité** — retirer les accès directs et le code local, appliquer un second facteur au personnel, analyser les pièces avant lecture et valider les secrets, sauvegardes chiffrées et délais de reprise.
2. **Protection des mineurs** — faire tester le parcours de signalement à des adultes volontaires avec identités fictives. Vérifier la confidentialité du dossier et la capacité de prise en charge de bout en bout. Obtenir une revue juridique adaptée au pays.
3. **QA et mobile** — tester la coupure GPS, le changement de compte sur appareil partagé, l’écran verrouillé, les réponses retardées, la reprise réseau et les notifications sur Android et iOS. Vérifier les traces hors application.
4. **Capacité** — exercer la charge du cahier sur une plateforme isolée. Mesurer la propagation des retraits, la latence au 95e percentile, les refus de réservation et les alertes en retard. Aucun résultat fonctionnel ci-dessus ne garantit cette capacité.

## Vérification finale par l’intégrateur

Après le contrôle indépendant, les migrations 0003 et 0004 sont passées depuis 0002 et sur une base vide. Les 48 tests serveur sont passés de nouveau après réglage du délai de lecture Redis. Le [scénario Chromium](../apps/flutter/integration_test/app_test.dart) a soumis sur une base isolée un objectif saisi au clavier, vérifié le total de 5 000 F CFA et retrouvé la [demande dans les séances](demande.png) avec son objectif. Le journal du serveur de cet essai ne signale plus de rupture Redis. La tenue du flux sur longue durée reste à mesurer.
