# Flutter Web et Django sur Vercel

Le projet [superprof-apps](https://vercel.com/gdeyedianemarleine-2016s-projects/superprof-apps) sert le [client Flutter](https://superprof-apps.vercel.app/) et l’[API Django](https://superprof-apps.vercel.app/api/health) sur le même domaine. Un seul projet suffit. Ne dupliquez pas les secrets sur un deuxième projet.

## Ouverture de superprof-apps

Sur le domaine de production `superprof-apps.vercel.app`, le serveur et le client sélectionnent le profil de production quand le schéma Neon `minprof`, les services et la clé de signature sont configurés. Le projet est identifié par les variables système Vercel `VERCEL_ENV` et `VERCEL_PROJECT_PRODUCTION_URL`. Conserver ces variables système activées. Les aperçus restent fermés.

1. Dans les [variables Vercel](https://vercel.com/gdeyedianemarleine-2016s-projects/superprof-apps/settings/environment-variables), choisir **Production**. Pendant la préparation, définir `MINPROF_OPEN=false` si les inscriptions doivent rester fermées.
2. Conserver la clé `DJANGO_SECRET` existante si elle a déjà servi. Pour une première installation, générer 64 caractères aléatoires avec un gestionnaire de mots de passe, conserver une sauvegarde sécurisée et enregistrer la clé comme variable sensible. Elle protège aussi le chiffrement des données. Ne jamais la publier.
3. Après les contrôles des services, définir `MINPROF_OPEN=true` ou retirer la fermeture explicite sur ce domaine. Redéployer depuis **Deployments**. Les autres hôtes demandent une activation manuelle décrite plus bas.
4. Vérifier [la santé du service](https://superprof-apps.vercel.app/api/health). Attendre `status=configured` et `registration=open` puis ouvrir le site et tester la connexion avec son propre numéro. L’ouverture ne valide ni la livraison des SMS ni les traitements asynchrones.
5. Pour refermer les inscriptions et les routes métier, remettre `MINPROF_OPEN=false` et redéployer. Garder les secrets en place.

Le workflow Flutter compile Web, APK de test et application iOS non signée. Le domaine HTTPS de production est la valeur par défaut. Pour utiliser une autre origine, configurer la variable de dépôt GitHub Actions `MINPROF_API_URL`. Les distributions sur les boutiques nécessitent les signatures de l’éditeur.

## Construire

Sélectionner la branche main, le répertoire apps et le profil Other. La racine du dépôt est également prise en charge. Désactiver les surcharges des commandes d’installation, de compilation et du dossier de sortie. La configuration Git appelle `node build-web.mjs`, dépose uniquement le client dans public et confie api/index.py au runtime Python 3.12. Le paquet Fiona fournit GDAL et GEOS. La bibliothèque Expat pour Linux x86_64 et ARM64 peut être reconstruite avec `bash infra/vercel-expat.sh`. Le fichier minprof-web.tgz contient les deux versions du client vérifiées par empreinte des sources. Un changement du client déclenche une compilation Flutter si l’export est périmé.

Retirer MINPROF_API_URL et MINPROF_VALIDATED_HOST de Vercel. Pour les applications mobiles, MINPROF_API_URL reste une variable GitHub Actions. Ne jamais y placer de secret.

## Connecter Neon sans partager de mot de passe

Dans [Neon](https://console.neon.tech/), choisir le projet, vérifier la branche et la base de production, puis cliquer sur **Connect**. Choisir un rôle dédié. Copier uniquement l’URI PostgreSQL, sans la commande psql ni les guillemets. Dans [Vercel](https://vercel.com/gdeyedianemarleine-2016s-projects/superprof-apps/settings/environment-variables), créer **DATABASE_URL** en mode sensible pour **Production**. Ne jamais publier cette valeur dans Git ou dans une conversation. Supprimer les anciennes variables DB_HOST, DB_NAME, DB_USER et DB_PASSWORD si elles existent. Utiliser le mode pooler pour les requêtes Web et une URI directe sur l’hôte des migrations. Django impose la vérification du certificat et la liaison au canal TLS. Le secret doit contenir au moins 16 caractères.

Dans l’éditeur SQL Neon, vérifier la base sélectionnée et les extensions avant les migrations.

```sql
SELECT current_database(), current_user;
SELECT extname FROM pg_extension WHERE extname IN ('postgis', 'btree_gist');
```

Après vérification de la base, un rôle autorisé peut activer les extensions manquantes.

```sql
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS btree_gist;
```

DATABASE_URL seule laisse l’accueil fermé. Utiliser MINPROF_OPEN=false pendant la configuration des services. Redéployer après toute modification des variables.

## Configuration manuelle et services complémentaires

1. Dans les [variables Vercel](https://vercel.com/gdeyedianemarleine-2016s-projects/superprof-apps/settings/environment-variables), cibler **Production** uniquement. Laisser les prévisualisations sans accès aux services de production. Sans configuration, Flutter présente l’accueil fermé, Django répond configuration_required et les opérations métier renvoient 503.
2. Préparer les services du [guide de production](production.md) et reprendre les noms du [modèle](../.env.production.example). Renseigner MINPROF_ENV=production, MINPROF_TRUST_PROXY=true, MINPROF_ALLOWED_HOSTS=superprof-apps.vercel.app, DJANGO_SECRET aléatoire de 50 caractères minimum, MINPROF_CITY=abidjan. Stocker les secrets comme variables sensibles. Ne pas changer le secret après chiffrement sans plan de migration.
3. Créer une base [PostgreSQL avec PostGIS](https://console.neon.tech/) et les extensions postgis et btree_gist. Utiliser DATABASE_URL pour Neon. Pour une configuration séparée, renseigner DB_HOST, DB_PORT, DB_NAME, DB_USER, DB_PASSWORD, DB_SSLMODE=verify-full et DB_SSLROOTCERT=system avec une chaîne de certification publique. Prévoir une connexion directe pour les migrations. Renseigner REDIS_URL pour un [Redis](https://redis.io/docs/latest/operate/oss_and_stack/install/) TLS dédié avec accès natif aux bases 0 et 1 ou en mode base unique. Les mots de passe de ces deux services doivent compter au moins 16 caractères.
4. Configurer [SMS Gateway](https://docs.sms-gate.app/getting-started/private-server/) avec SMS_MODE=gateway, SMS_GATEWAY_URL en HTTPS finissant par /messages, SMS_GATEWAY_USER et SMS_GATEWAY_PASSWORD. Le téléphone et les SMS peuvent entraîner des frais. SMTP et Jèko restent facultatifs.
5. Sur un hôte privé avec Docker et les mêmes secrets dans .env.production, exécuter les commandes suivantes à la racine du dépôt après sauvegarde. Conserver un seul planificateur Celery par environnement.

```sh
docker compose -f compose.production.yaml build jobs
docker compose -f compose.production.yaml run --rm --no-deps jobs python manage.py check --deploy
docker compose -f compose.production.yaml run --rm --no-deps jobs python manage.py migrate
docker compose -f compose.production.yaml run --rm --no-deps jobs python manage.py check_launch --database-only
docker compose -f compose.production.yaml run --rm --no-deps jobs python manage.py import_subjects
docker compose -f compose.production.yaml run --rm --no-deps jobs python manage.py check_integrations
docker compose -f compose.production.yaml up -d jobs clamav
docker compose -f compose.production.yaml exec jobs python manage.py provision_staff admin
docker compose -f compose.production.yaml exec jobs python manage.py provision_staff support
docker compose -f compose.production.yaml exec jobs python manage.py provision_staff verifier
docker compose -f compose.production.yaml exec jobs python manage.py check_launch
```

6. Redéployer, vérifier /api/health et les intégrations depuis Vercel. Le statut configured confirme le chargement de Django et du catalogue géographique. Il ne vérifie ni les migrations ni les prestataires. Valider les parcours sur une recette isolée, puis définir MINPROF_OPEN=true et redéployer pour activer le client.

## Contraintes

Les processus Celery et ClamAV restent sur un hôte permanent. Le nom Docker clamav ne fonctionne pas depuis Vercel. Prévoir un accès réseau privé via MINPROF_CLAMAV_HOST et MINPROF_CLAMAV_PORT, sans exposer le port antivirus sur Internet. À défaut, les envois nécessitant l’analyse restent bloqués. Respecter la limite de taille des [fonctions Vercel](https://vercel.com/docs/functions/limitations). Les notifications utilisent le repli HTTP de 15 secondes en l’absence de WebSocket. Ne pas lancer les migrations à chaque démarrage d’une fonction.

## Vérifier ou initialiser neondb depuis GitHub Actions

Cette opération est indépendante de la connexion MCP. Dans [Neon](https://console.neon.tech/app/projects/patient-cell-39594757), vérifier le projet, la branche et la base neondb. Utiliser **Connect** et désactiver **Connection pooling** pour récupérer une URI directe avec un rôle autorisé à installer les extensions. Enregistrer cette URI uniquement dans le [secret Actions](https://github.com/gdeyedianemarleine/superprof/settings/secrets/actions/new) nommé `NEON_DIRECT_URL`. Le secret est réservé au travail d’administration. Conserver une URI avec pooler et un rôle applicatif dans Vercel.

Dans [Base Neon MINPROF](https://github.com/gdeyedianemarleine/superprof/actions/workflows/neon.yml), choisir **Run workflow**, branche main et mode **audit**. Le contrôle en lecture seule affiche les extensions et le nombre de relations publiques hors extensions. Il ne lit aucune donnée client. Si la cible est correcte et vide, le mode **init** installe PostGIS et btree_gist, applique les migrations, contrôle la base et importe les matières. Il refuse les tables ou vues préexistantes du schéma public. En cas d’interruption, vérifier l’état des migrations avant toute reprise. Pour une base existante, utiliser la procédure de migration après sauvegarde. Retirer le secret administratif après utilisation.

### Installation dans un schéma dédié

Lorsque le schéma public contient déjà des objets, utiliser **audit-isolated**. Le contrôle refuse les conflits avec Django et exige les extensions déjà installées. Si le contrôle autorise un nouveau schéma, **init-isolated** crée uniquement le schéma minprof et y installe les tables. Une seconde création est refusée. Relancer **audit-isolated** après installation.

Dans Vercel et sur les workers de cette installation, définir **MINPROF_DB_SCHEMA=minprof** en complément de DATABASE_URL. La connexion directe est utilisée pour garantir le chemin de recherche minprof,public à chaque connexion. En présence d'une URI Neon avec pooler, le pilote utilise l'adresse directe correspondante. Le rôle applicatif doit avoir accès au schéma minprof. Cette séparation organise les tables mais ne remplace pas les permissions par rôle. Conserver le même paramètre pour toutes les futures migrations.

## Vérifier Redis et les SMS avant ouverture

Dans les [variables de production](https://vercel.com/gdeyedianemarleine-2016s-projects/superprof-apps/settings/environment-variables), conserver les réglages Neon et laisser MINPROF_ENV absent pendant ces contrôles.

- Créer une instance Redis dédiée à MINPROF avec TLS et le protocole Redis natif. [Redis Cloud](https://cloud.redis.io/) propose des offres selon la région et les quotas disponibles. Vérifier la disponibilité de TLS et la compatibilité avec Celery et Channels, notamment les commandes bloquantes, Pub/Sub et les scripts Lua. Utiliser une politique sans éviction pour éviter de perdre des tâches. Une URL REST ne convient pas.
- Enregistrer REDIS_URL comme secret au format rediss://utilisateur:mot-de-passe@hôte:port sans paramètres supplémentaires. Encoder les caractères réservés du mot de passe. Pour une offre limitée à la base 0, définir MINPROF_REDIS_SINGLE_DB=true sur Vercel et les workers. Cette option sépare les clés de cache par préfixe. Ne pas vider la base car elle contient aussi les tâches de fond.
- Configurer [la passerelle SMS](sms.md) avec SMS_MODE=gateway, SMS_GATEWAY_URL en HTTPS terminée par /messages, SMS_GATEWAY_USER et SMS_GATEWAY_PASSWORD. Ne publier aucun secret dans le client Flutter.
- Redéployer puis consulter [l’état de l’API](https://superprof-apps.vercel.app/api/health). En préouverture, redis=reachable confirme un PING sur chaque base utilisée. sms=configured valide uniquement la forme des paramètres. Aucun SMS ne part. Le contrôle ne valide ni les droits d’écriture Redis ni la livraison sur téléphone. Les résultats sont conservés cinq minutes au plus par processus. configuration_required indique un réglage absent ou invalide et unavailable une connexion impossible.
