# MINPROF V15 · Contrôles avant ouverture

Le parcours client n’inclut plus de profils préremplis, de positions inventées, de rues dessinées au hasard, de portraits attribués par défaut, de choix d’un compte partagé ou d’affichage d’un code de connexion. Les [accès](v15-accueil.png) ouvrent un [formulaire vide](v15-acces.png). Une offre doit être créée par un répétiteur. Les sources géographiques et scolaires apportent du contexte, sans servir à peupler les listes d’utilisateurs.

## Résultats constatés

| Contrôle | Résultat |
|---|---|
| PostgreSQL/PostGIS et Redis | Les 294 tests Django ont réussi sur l’hôte puis dans l’image Docker avec GDAL de Debian Trixie. Les tests isolés couvrent aussi les accès refusés, les rôles, les réservations et les paiements. |
| Nouvelle base | Migrations 0001 à 0022 appliquées. Premier import de 13 matières, deuxième import sans ajout. Aucun compte, aucune offre, aucune réservation. |
| Services externes | L’actualisation de trois séries sur la Côte d’Ivoire a réussi via l’API de la Banque mondiale. Les dernières observations reçues concernent 2024. |
| Flutter | Analyse Dart sans anomalie, 160 tests réussis, build Web réussi. Contrôles des permissions Android et du manifeste iOS réussis. |
| Chromium | Intégration Flutter réussie. Les contrôles aux largeurs 390, 768 et 1 280 pixels ont ouvert les formulaires et les choix du personnel sans envoyer de SMS. |
| Protection des pièces | Contrôles de structure et refus si l’analyse est indisponible. Les réponses antivirus sont simulées uniquement dans les tests isolés. |
| Déploiement | Configurations Compose vérifiées, image Django construite, contrôle système sous UID 10001 réussi. Trois tests du relais HTTP Vercel réussis. Les tests de configuration de production utilisent des paramètres isolés. |

La suite d’intégration continue est consultable dans [GitHub Actions pour l’API](https://github.com/gdeyedianemarleine/superprof/actions/runs/49498238193) et [GitHub Actions pour Flutter](https://github.com/gdeyedianemarleine/superprof/actions/runs/49498405814). Les scripts de test et données synthétiques nécessaires aux tests restent dans le dépôt de développement. Ils sont exclus de l’archive de livraison et de l’image serveur.

## Contrôles encore ouverts

Le diagnostic de l’environnement de travail signale que la production n’est pas activée, que la passerelle SMS et les comptes internes sont absents, et que la tâche périodique et ClamAV ne sont pas disponibles dans cette instance. Le diagnostic d’intégration indique aussi que l’e-mail et Jèko sont désactivés. Aucun SMS, e-mail, débit ou remboursement réel n’a été effectué. Aucun test de bout en bout sur téléphones physiques n’a été mené.

L’API et le site n’ont pas été exposés publiquement. Les applications mobiles ne sont pas distribuées. La V15 ne génère pas de binaire pointant vers une adresse factice. Voir [la liste des accès et la procédure](production.md). Les vérifications d’hébergement, les conditions légales, les sauvegardes et la validation des zones relèvent de l’ouverture réelle.
