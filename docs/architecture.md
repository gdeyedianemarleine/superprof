# Architecture du pilote local

## Décisions

Un ASGI sert Flutter Web et DRF sur la même origine. La politique navigateur refuse les requêtes interorigines avec en-tête personnalisé, sans ouverture CORS. Le cookie de session HttpOnly SameSite Strict est sécurisé sur HTTPS. Le mobile envoie un Bearer en mémoire. Les sessions expirent après huit heures. La limitation Redis protège les codes simulés, les origines, les PIN et les recherches. Ce dispositif local n’a pas reçu de revue de sécurité. Prévoir CSRF standard, authentification renforcée, renouvellement protégé, gestion centralisée des secrets, quotas réseau et analyse des pièces avant ouverture.

La localisation de recherche est un PointField geography SRID 4326 avec GiST. PostGIS effectue ST_DWithin et ST_Distance, en mètres, longitude avant latitude. Une base SQLite ne permettrait pas de tester les exclusions d’agenda et le comportement spatial utilisés ici. Les fenêtres hebdomadaires et exceptions sont en minutes locales. Les marges d’agenda valent dix minutes de chaque côté. L’heure immédiate proposée est maintenant + 45 minutes. Le trajet reste à confirmer, faute de fournisseur validé. L’illustration locale évite d’envoyer les lieux à un service tiers. Elle n’est pas géoréférencée.

Le composant Feed gère la recherche, les générations et versions, le canal WebSocket, la péremption et le repli HTTP à 30 secondes. Channels recalcule un instantané par abonnement toutes les trois secondes. Les messages complets supportent les trous de version. Ce choix simplifie le pilote mais ne convient pas encore aux objectifs de charge. Redis gère le cache et la file Celery, sans diffusion d’une position brute. L’application consulte les événements persistés dans la transaction pour les alertes internes. Aucun connecteur de diffusion externe n’est actif.

## Relations

```mermaid
erDiagram
 Account ||--o{ Session : ouvre
 Account ||--o{ Consent : donne
 Account ||--o{ Child : accompagne
 Account ||--o{ Home : choisit
 Account ||--o{ Offer : enseigne
 Account ||--o{ Document : soumet
 Subject ||--o{ Offer : concerne
 Session ||--o| Presence : active
 Session ||--o{ Search : lance
 Home ||--o{ Search : origine
 Home ||--o{ Quote : lieu
 Offer ||--o{ Quote : prix
 Quote ||--o| Booking : fige
 Child ||--o{ Booking : suit
 Booking ||--o| Allocation : reserve
 Booking ||--o{ Message : contient
 Booking ||--o{ Ticket : signale
 Booking ||--o{ Reminder : rappelle
 Account ||--o{ Event : recoit
 Account ||--o{ Receipt : rejoue
```

Les comptes portent le rôle et l’agenda. Une présence par répétiteur. Un enfant par allocation avec exclusion PostgreSQL sur [début, fin[ et une seconde exclusion sur la plage réservée du professeur, initialement nulle. La confirmation verrouille les comptes puis l’enfant. Un conflit renvoie 409. Les messages et bilans sont réservés aux deux participants. Le lieu privé est copié et chiffré dans la séance. Les points des favoris restent lisibles par le serveur PostGIS, à protéger par le chiffrement de l’infrastructure.

## Contrat de développement

Routes dans [openapi.json](openapi.json), exportées depuis le même registre que le serveur. Cet inventaire ne décrit pas tous les schémas. Les exemples exécutables sont dans apps/services/api/core/tests.py. Le préfixe est /api/v1. Envoyer X-Minprof avec la valeur 1 et Content-Type application/json. X-Mobile à 1 retourne un token pour Authorization Bearer. Après identification, le client joint X-Minprof-Session avec le session_id reçu pour écarter les requêtes issues d’un onglet resté sur une autre session. Les écritures de séance exigent Idempotency-Key sauf génération du code. Une commande exige la version retournée par GET bookings.

| Étape | Corps JSON ou résultat |
|---|---|
| POST auth/demo | `{"account":0,"role":"parent"}` |
| GET addresses et household/learners | Identifiants privés du foyer |
| POST searches | `{"home":"UUID","subject":"Physique-chimie","grade":"3e","duration":90,"budget":5000,"radius":5000,"start":null}` |
| WS /events | Envoyer `{"id":"UUID"}` avec cookie ou propriété token mobile. Réponse `{"type":"search.snapshot","id":"UUID","version":3,"items":[],"time":"2026-12-14T15:00:00+00:00"}` |
| POST quotes | `{"search":"UUID","offer":"UUID","child":"UUID","objective":"Distinguer masse et poids"}` |
| POST bookings | `{"quote":"UUID","child":"UUID"}` |
| POST bookings/{id}/actions | `{"action":"accept","version":1,"arrivalConfirmed":true}` |
| GET bookings/{id}/meeting | Enseignant affecté uniquement, séance confirmée, fenêtre H−60 à la fin prévue, lecture auditée et cache interdit |
| POST me/presence | Consentement GPS préalable et compte validé |
| PUT me/presence/{id} | seq, measured en ISO UTC, accuracy en mètres, lon, lat, toutes les valeurs obligatoires |
| DELETE me/presence/{id} | Retrait du point |

Le canal attend une authentification sous dix secondes et ferme après huit minutes. Son activité seule ne renouvelle pas la recherche. Le client surveille le dernier instantané, interroge le serveur en HTTP quand le canal devient silencieux et réessaie la connexion. Le délai de lecture Redis est de quinze secondes afin de laisser finir les lectures bloquantes de cinq secondes de Channels.

Les modules pedagogy.py, privacy.py et resolution.py traitent respectivement le suivi pédagogique, les demandes d’exercice des droits et la clôture des signalements. Voir [la supervision](supervision.md) pour les règles de visibilité.

Actions principales dans lessons.py. Les réponses incluent selon le cas code, message et request_id. 401 signifie session invalide, 403 rôle interdit, 404 objet inaccessible, 409 état ou créneau en conflit, 410 expiration, 422 saisie invalide, 429 quota. Le client du Web utilise les mêmes routes dans network.dart et les vues, sans génération automatique.

## Exploitation

Migrations 0001 et 0002 sur base vide, puis 0002 sur copie restaurée de 0001. Employer un compte autorisé à installer PostGIS et btree_gist en local. Le retour arrière en production n’est pas validé. Préférer restauration dans une autre base et validation des comptes, engagements et alertes avant bascule.

L’exercice local a utilisé pg_dump -Fc et pg_restore -e dans minprof_restore, en excluant les données de Session, Presence et Search. Décompte de présence après restauration égal à zéro. Le [nouvel exercice de reprise](reprise-postgresql.md) vérifie le chiffrement age et la restauration des schémas public et minprof sur PostgreSQL 17 local. Garder les clés hors des archives. Les journaux de transactions, la reprise à 15 minutes et la remise en service sous 4 heures restent à valider. Vérifier les rappels en attente avant de relancer Beat après une restauration.

Sur une copie locale de test avec les comptes fictifs, exécuter `docker compose exec -e MINPROF_ENV=test api python manage.py benchmark`. Le banc annule sa transaction. Une série de 30 recherches séquentielles du moteur sur 1 000 offres compatibles a donné une médiane de 333,0 ms et un p95 de 552,7 ms sur l’hôte pendant des compilations. Elle exclut transport, clients, abonnements simultanés et ingestion GPS. Le plan [plan.txt](plan.txt) force la désactivation du parcours séquentiel sur le petit jeu de données pour vérifier que l’index est utilisable.

## Ressources visuelles

Polices Manrope sous OFL dans apps/flutter/assets. Portraits d’illustration téléchargés depuis images.unsplash.com, identifiants photo-1531123897727-8f129e1688ce et photo-1531384441138-2736e62e0919. Remplacer les portraits de démonstration avant toute communication commerciale. Carte schématique dessinée en Flutter.

## Repères, modération et indicateurs nationaux

- GET `me` retourne `public_places` pour le parent. POST `addresses` accepte par exemple `{"near":"chu-cocody","area":"Cocody","label":"Près du CHU","confirmed":false}`. Le serveur résout le repère localement, contrôle la distance dans PostGIS et refuse toute combinaison avec des coordonnées ou une confirmation. Les requêtes des familles restent sur MINPROF. [Sources des repères](reperes.md).
- POST `reviews/{id}/report` utilise l’identifiant de séance et sa version. POST `reviews/{id}/appeal` utilise l’identifiant et la version du dossier. GET `admin/reviews` et POST `admin/reviews/{id}` sont réservés à l’assistance affectée. Les versions périmées entraînent un refus 409. Le journal administratif ne reproduit aucun commentaire ni motif.
- GET `admin/education` requiert le rôle admin. La lecture utilise Redis ou le fichier embarqué. La commande explicite `refresh_education` télécharge les trois archives publiques HTTPS et remplace le cache après validation de toutes les séries. Aucune donnée d’utilisateur ne figure dans les requêtes. [Données et conditions](donnees-education.md).

## Agenda et disponibilité

`GET /api/v1/me` expose l’agenda du titulaire et `calendar_version`. Le répétiteur transmet cette version à chaque remplacement intégral de son agenda. Une version absente ou invalide entraîne une réponse 422. Une mise à jour concurrente entraîne une réponse 409. Le compte est verrouillé durant le contrôle et la mise à jour. L’absence de changement laisse la version inchangée. Le compteur est indépendant de la version du dossier de vérification.

```http
PUT /api/v1/me/calendar
Content-Type: application/json
X-Minprof: 1

{"version":1,"calendar":{"0":[[480,720],[840,1080]],"2027-01-04":[]}}
```

Les jours vont du lundi 0 au dimanche 6. Une clé absente de la semaine type ferme ce jour. Une clé de date remplace la semaine pour cette date. Une liste vide ferme la journée. Les plages adjacentes fusionnent, les chevauchements rejettent la modification complète. Le pilote accepte jusqu’à 24 plages par jour et 366 exceptions. Ces limites sont des choix d’implémentation.

`GET /api/v1/searches/{id}/slots?offer={uuid}` est limité au propriétaire de la session de recherche. La consultation ne renouvelle pas la recherche. L’offre doit toujours apparaître dans les résultats autorisés. Le serveur prend en compte les réservations et les marges de trajet, sans transmettre l’agenda ni la géolocalisation. Les suggestions ne tiennent pas lieu de réservation pour l’enfant.

Le pilote essaie des départs au quart d’heure, au moins 45 minutes après la consultation. Pour chaque date, il cherche au plus trois départs proches de 9 h, 14 h et 17 h, sans exclure les autres plages de la journée. Les horaires ne sont donc pas exhaustifs. La recherche manuelle reste disponible. Le quota est de 60 consultations par parent sur dix minutes. La réponse contient `offer`, `timezone`, `duration`, `total` en XOF et `slots` en UTC. Les contrôles habituels sont rejoués lors de la nouvelle recherche, du devis et de la demande.

## Septième itération

### Recherche et secteurs

`POST searches` vérifie la matière active, la classe et la durée auprès des offres actives de répétiteurs actifs et approuvés, avant toute création de recherche. Une combinaison absente reçoit HTTP 422. Le secteur, les disponibilités et les autres filtres déterminent ensuite les résultats de la recherche. Le flux de recherche et HTTP transmettent les mêmes champs `zones` et `items[].zone`. Le calcul porte sur les vingt résultats visibles au maximum. Les distances reprennent les tranches publiques. Les groupes adjacents sont réunis pour éviter les tranches d’une seule fiche. À défaut, le secteur général est affiché. Un secteur peut contenir une seule offre. Ces regroupements ne garantissent pas l’anonymat face à des recherches répétées.

### Dossiers et justificatifs

`GET admin/applications` charge les métadonnées des dernières pièces attribuées sans charger leur contenu. Chaque dépôt incrémente la version, retire l’approbation et coupe la présence. Le serveur refuse de servir une pièce remplacée. Pour valider via `POST admin/applications/{id}/decision`, joindre la version, le motif et les contrôles `checks.identity`, `checks.diploma` et `checks.profile`. Les deux identifiants doivent correspondre aux dernières pièces et le vérificateur doit avoir obtenu les deux fichiers. Une décision négative exige également un motif. Le journal de lecture ne certifie pas la validité des pièces.

### Absences et assistance

Les actions `absence` et `absence_reply` acceptent un motif de 1 à 500 caractères et la version de la séance. La réponse incrémente également la version du dossier d’assistance. Les décisions sur les absences exigent cette version. Les champs `kind`, `reply` et `replied_at` sont réservés à l’agent affecté dans `admin/tickets`. Une contrainte PostgreSQL permet une seule déclaration d’absence par séance. Chaque passage du nettoyage Celery réexamine les dossiers ouverts sans agent éligible et ignore les dossiers verrouillés jusqu’au passage suivant. Une décision humaine reste nécessaire. La disponibilité d’un compte d’assistance éligible est indispensable au traitement.
