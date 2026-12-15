# MINPROF · Cours à domicile en Côte d’Ivoire

[Configurer le lancement](docs/production.md) · [API OpenAPI](docs/openapi.json) · [Données géographiques](docs/catalogues-civ.md) · [Compilations](https://github.com/gdeyedianemarleine/superprof/actions)

Les familles et les répétiteurs accèdent au service par téléphone vérifié. Les équipes d’administration, de vérification et d’assistance disposent d’un accès Web dédié. Les offres, disponibilités, évaluations, paiements et réservations proviennent des opérations enregistrées dans la base de l’instance. Une installation neuve commence sans comptes et sans annonces.

![Accueil MINPROF](docs/v15-accueil.png)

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
