# Une liste fiable même si le réseau se coupe

**Décision proposée.** Avant d’ouvrir une deuxième commune, vérifier qu’une famille ne peut plus sélectionner un professeur retiré et qu’une recherche planifiée aboutit sans GPS. Financer d’abord la fiabilité de la liste. La carte n’a pas besoin de recevoir une position de professeur.

## Point de départ vérifié dans le commit 17f5c56

Revue du code et des rapports existants. Aucun nouveau banc de charge exécuté pour cette note.

| Élément vérifié | Interprétation |
|---|---|
| [Banc Django](../../apps/services/api/core/management/commands/benchmark.py) et [mesure consignée](../architecture.md) | 30 appels séquentiels à `candidates` sur 1 000 offres proches et compatibles. Médiane 333,0 ms, p95 empirique 552,7 ms, soit la 29e valeur triée. Heure figée, une famille et une transaction annulée. Cette mesure exclut les avis, la concurrence, le réseau et Flutter. |
| [Plan spatial](../plan.txt) | Index utilisable pour ST_DWithin, avec parcours séquentiel désactivé. Vérifier le choix naturel de PostgreSQL sur des densités réalistes. |
| [Moteur](../../apps/services/api/core/geo.py) | Deux rayons et filtre d’expiration sur le signal en mode immédiat. Aucune présence exigée en mode planifié. Tous les candidats proches sont matérialisés en Python avant le tri et la limite de 20. Tous les avis des 20 profils sont lus pour en afficher au plus dix chacun. |
| [Canal](../../apps/services/api/core/asgi.py) et [flux Flutter](../../apps/flutter/lib/features/discovery/feed.dart) | Un recalcul complet par abonnement, puis trois secondes de pause. Chaque réponse réécrit la recherche et repousse son échéance de dix minutes. Le client lance le repli HTTP après une erreur ou fermeture du canal. Un canal muet peut rester ouvert sans déclencher ce repli. |
| [Tests serveur](../../apps/services/api/core/tests.py) | Les cas de référence incluent les bornes de rayon, l’expiration à 90 secondes et la remontée du second professeur après retrait. Le test de flux observe un abonnement. |

## Budget de charge à éprouver

Le [cahier, chapitre 8](../cahier.md) fixe 1 000 enseignants actifs, 200 recherches simultanées, 35 mesures acceptées par seconde pendant 30 minutes. Il impose un p95 de recherche inférieur à 1,5 seconde hors carte et une mise à jour en moins de 5 secondes au p95. Les chiffres ci-dessous sont des **projections**.

- À 35 mesures/s pendant 1 800 secondes, le serveur reçoit 63 000 mesures. Répartir les phases d’émission pour éviter un envoi de tous les téléphones à la même seconde. À titre d’exemple, 975 téléphones toutes les 30 secondes et 25 en déplacement toutes les 10 secondes donnent 35/s.
- Avec 200 abonnements, le rythme théorique maximal en régime stable approche 66,7 recalculs/s, soit 120 000 sur 30 minutes hors reconnexions et en ignorant les temps de calcul. En pratique, le temps de traitement allonge la période. Un débit plus faible peut donc signaler une saturation.
- Pour une réponse de 10 Kio supposée, 600 envois représenteraient 5,86 Mio par famille en 30 minutes, avant surcoûts réseau. Mesurer les octets sur le fil. Proposer un plafond de 1 Mio sur 30 minutes pour une liste stable avec actualisations légères, hors images, chargement initial, carte et navigation.
- À 35 mesures/s, un recalcul de toutes les recherches à chaque mesure provoquerait jusqu’à 7 000 recalculs/s. Regrouper les changements par recherche concernée et ne transmettre que les différences visibles, dont la nouvelle échéance du signal. Les expirations et retraits doivent aussi être déclenchés en l’absence de nouvelles mesures.
- Budget indicatif par recherche de 1 400 ms, dont 450 ms de requêtes, 300 ms de file et traitement serveur, 450 ms de transport et 200 ms de rendu. Pour les mises à jour, réserver 1 s au regroupement, 1,5 s au traitement et 1,5 s au transport et à l’affichage. Ces enveloppes ne remplacent pas les percentiles mesurés de bout en bout.

## Ordre de mise en œuvre

1. **Sécuriser le temps et la reprise.** Calculer la durée restante à partir de l’heure serveur et de la date d’expiration, déduire prudemment le temps de transit et compter localement avec une horloge monotone. Actualiser l’âge affiché, vérifier de nouveau au retour au premier plan. Après deux battements manqués, signaler l’interruption, consulter par HTTP toutes les 30 s et reconnecter avec délai progressif aléatoire. Ne jamais prolonger une présence grâce à un battement. Invalider la vue sur retrait du consentement, déconnexion ou changement de rôle. Une réservation déjà confirmée reste valide.
2. **Réduire le travail par recherche.** Conserver Django et PostGIS. Mesurer le plan complet avec `EXPLAIN (ANALYZE, BUFFERS)` sur une base fictive sans forcer l’index. Filtrer les deux rayons, l’agenda, les blocages et le prix avant la limite. Si l’agenda reste en Python, lire par lots ordonnés jusqu’à obtenir 20 offres admissibles, en conservant tous les ex æquo nécessaires au classement déterministe. Charger les avis à l’ouverture de la fiche. Revalider uniquement l’offre visée lors d’une commande avec les mêmes règles.
3. **Limiter la diffusion.** Après validation en base, émettre une invalidation interne pour les anciennes et nouvelles zones potentiellement concernées, y compris les zones adjacentes au rayon. Regrouper les invalidations dans Redis pendant au plus une seconde. Recalculer sous les droits de chaque foyer. Envoyer une version croissante, resynchroniser par instantané après une lacune. Limiter les abonnements par session, interrompre les recherches inactives et dissocier activité du client et écriture serveur. Une séance planifiée ne doit pas être recalculée à chaque mouvement GPS.
4. **Étendre seulement après mesure.** Séparer les travailleurs ASGI et les tâches différées, borner les connexions PostgreSQL et mesurer les files avant d’ajouter des instances. Préserver les contraintes d’exclusion dans la base d’écriture. En cas de saturation, suspendre le direct avec un message explicite et maintenir la planification si elle reste fiable.

## Recette proposée avant ouverture

Sur une base jetable, garder 200 recherches privées simultanées, renouveler cinq recherches par seconde avec des comptes distincts et injecter 35 mesures/s avec des séquences valides. Après cinq minutes de montée, maintenir le plateau 30 minutes. Répéter trois fois sur la même configuration documentée, avec origines réparties puis concentrées à Cocody. Tester séparément les parcours planifiés sans GPS. Garder un scénario témoin avec 400 m occupé, 850 m libre et 1 600 m libre.

| Perturbation | Critère de décision |
|---|---|
| Retrait du premier profil, franchissement du rayon ou changement d’agenda | Mesurer le temps entre validation serveur et liste réellement affichée avec un identifiant de test éphémère. p95 inférieur à 5 s en ligne. Compter toute mise à jour attendue manquante comme un échec. |
| Canal silencieux, coupure de 120 s, horloge du téléphone décalée de deux minutes | Aucun envoi hors ligne. Disparition locale à l’échéance et au plus tard après 90 s sans état fiable. Reprise sur un instantané nouveau, filtres conservés. |
| 5 000 m puis 5 001 m, paquets 9 puis 8, permissions retirées, arrêt du capteur | Respect du rayon inclusif, aucun retour du paquet périmé. Aucune coordonnée dans les résultats, les événements ou les journaux. |
| 200 reconnexions et double acceptation | Aucune fuite entre foyers. Une seule allocation et un conflit explicite. Vérifier le p95, les erreurs et la récupération du retard après la rafale. |

Conserver des métriques agrégées de p50, p95, p99, erreurs, retards, octets transférés, temps de trame Flutter et consommation de batterie par appareil de test. Séparer indisponibilité du service et perte réseau du terminal. Pour une disponibilité mensuelle de 99,5 %, le budget d’indisponibilité est de 216 minutes sur 30 jours. Un essai de 30 minutes ne démontre pas cet engagement.

## Veille technique

Chaque mois, le responsable technique compare les versions verrouillées aux [avis de sécurité Django](https://www.djangoproject.com/weblog/), aux [notes Flutter](https://docs.flutter.dev/release/release-notes) et à la documentation [PostGIS ST_DWithin](https://postgis.net/docs/ST_DWithin.html). Avant chaque mise à jour, rejouer les bornes spatiales, la reprise hors ligne et le parcours sur un appareil Android d’entrée de gamme. Traiter immédiatement les avis critiques applicables. Revoir trimestriellement le coût du trafic par recherche et la qualité des trajets estimés avec des familles volontaires, sans conserver d’historique GPS.
