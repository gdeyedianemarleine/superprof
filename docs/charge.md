# Recherche à Cocody sous charge concurrente

**520 recherches sur 520 conformes.** Sur cette machine, passer de quatre à huit clients a presque doublé le temps d’attente au 95e percentile sans augmenter le débit. Le prochain essai doit mesurer où se forme l’attente avant de multiplier les travailleurs.

| Clients simultanés | Recherches | Échecs | Médiane | p95 | Durée du palier | Succès par seconde |
|---:|---:|---:|---:|---:|---:|---:|
| 1 | 40 | 0 | 71,42 ms | 101,89 ms | 2,844 s | 14,06 |
| 4 | 160 | 0 | 117,44 ms | 220,29 ms | 5,440 s | 29,41 |
| 8 | 320 | 0 | 258,52 ms | 454,51 ms | 11,242 s | 28,47 |

## Reproduire

Depuis la racine du projet, avec la pile locale reconstruite et active, utiliser cette commande.

```sh
docker compose exec -e MINPROF_ENV=test -e DB_NAME=minprof_loadpilot api python manage.py loadpilot
```

L’exécution mesurée utilisait Python sur l’hôte et PostgreSQL/PostGIS et Redis locaux dans des conteneurs. Le système Linux partagé disposait d’un quota de quatre processeurs et de 16 Gio de mémoire. Avec les dépendances Python installées et les ports locaux PostgreSQL et Redis accessibles, la commande équivalente est la suivante.

```sh
cd apps/services/api
MINPROF_ENV=test DB_NAME=minprof_loadpilot python manage.py loadpilot
```

La [commande](../apps/services/api/core/management/commands/loadpilot.py) exige le mode test et le nom réservé indiqué. Elle crée une base PostgreSQL de test au nom aléatoire, applique les migrations, puis la supprime en fin d’exécution. Le compte local doit avoir le droit de créer une base et les extensions spatiales. Les compteurs de quotas expirent dans la base Redis de test. Aucun appel ne vise le serveur de démonstration.

## Ce qui est chronométré

Chaque client Django utilise sa propre famille fictive, sa session et sa connexion de travail. Après une requête d’échauffement exclue des statistiques, les clients démarrent ensemble. Chaque client envoie 40 demandes successives sans pause et attend sa réponse avant la suivante. Le temps mesuré inclut la requête interne au point d’entrée `POST /api/v1/searches`, l’authentification, le quota, la transaction SQL, le classement géographique, le rendu JSON et le contrôle du résultat. Un code différent de 200, une exception ou une liste incorrecte compte comme échec. Le p95 est la valeur classée au rang supérieur ou égal à 95 % de l’effectif des succès.

Les 1 000 profils de test sont éligibles, situés sur un axe à distances croissantes et disponibles toute la journée. Chaque recherche demande 90 minutes de physique-chimie en 3e, rayon de 5 km et plafond de 5 000 F. Le contrôle vérifie les vingt premiers noms dans l’ordre attendu et le total de 5 000 F pour chaque offre. Les mesures GPS sont rafraîchies au début de chaque palier. Le jeu ne comporte ni avis ni conflits d’agenda.

## Limites et décision

Ces chiffres concernent une seule série courte. Aucun trafic HTTP réel, abonnement WebSocket, rendu Flutter ni flux GPS pendant les mesures. Les requêtes attendent les réponses précédentes, ce qui limite naturellement la pression sous saturation. Les chiffres ne se comparent pas directement au banc séquentiel historique, qui retournait les 1 000 candidats du moteur sans passer par l’API.

Le seuil de 1,5 s reste à vérifier de bout en bout. Reprendre le [protocole de charge du pilote](strategie/performance-geo.md) avec 200 recherches privées, 35 mesures par seconde et 30 minutes de plateau. Mesurer séparément attente de connexion, SQL, temps processeur Python et délai de diffusion des retraits.
