# MINPROF · Cours à domicile en Côte d’Ivoire

[Tableaux de bord et recherche](docs/tableaux-de-bord.md) · [Configurer le lancement](docs/production.md) · [API OpenAPI](docs/openapi.json) · [Données géographiques](docs/catalogues-civ.md) · [Compilations](https://github.com/gdeyedianemarleine/superprof/actions)

Les familles et les répétiteurs accèdent au service par téléphone vérifié. Les équipes d’administration, de vérification et d’assistance disposent d’un accès Web dédié. Les offres, disponibilités, évaluations, paiements et réservations proviennent des opérations enregistrées dans la base de l’instance. Une installation neuve commence sans comptes et sans annonces.

![Accueil MINPROF après ouverture des inscriptions](docs/accueil-inscriptions.png)

## Démarrer

Le [guide de production](docs/production.md) décrit la préparation d’une base neuve, les services requis et les contrôles avant publication. Garder les identifiants sur le serveur. Les anciens rapports dans docs décrivent les versions correspondantes et ne constituent plus des procédures de lancement.

Pour construire le Web avec Flutter 3.35.7, exécuter depuis apps/flutter les commandes suivantes.

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build web --release --no-pub --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none
```

Depuis la racine, `docker compose --profile scan up --build` démarre le développement local sur le port 3000 avec un volume séparé. Le code SMS ne s’affiche jamais dans l’application. Sans passerelle, la connexion reste indisponible. Ne pas ouvrir ce serveur local sur Internet.

## Tests

La suite Django nécessite PostgreSQL avec PostGIS et Redis isolés. Depuis apps/services/api, exécuter `MINPROF_ENV=test python manage.py test core --parallel 2 --noinput` après installation des dépendances de requirements.txt. Les jeux de tests automatisés restent séparés du site et exclus de l’image Docker. Ne jamais lancer la suite avec des identifiants de production.

Les scripts de parcours historiques tests/pilot*.py et les captures des versions précédentes ne servent pas à la mise en service. Le contrôle courant est tests/launch_web.py. Il vérifie la page publique sans saisir de numéro ni envoyer de message.

## Upstash Redis pour TypeScript

Utiliser Node 24 et `npm ci` à la racine. Dans le fichier privé `.env`, renseigner `UPSTASH_REDIS_REST_URL` et `UPSTASH_REDIS_REST_TOKEN`. Exécuter `npm run check:redis` pour vérifier les types et la connexion avec PING. Charger les variables avant d’importer `redis` ou `createRateLimiter` depuis `lib/redis.ts` côté serveur. Pour les limites de débit, utiliser un identifiant opaque et vérifier le résultat de `limit()` avant de traiter la demande.

Les identifiants REST sont réservés au client TypeScript. Django, Channels et Celery utilisent une connexion Redis native TLS via `REDIS_URL`. Une base temporaire non revendiquée ne doit contenir aucune donnée personnelle ou de production.
