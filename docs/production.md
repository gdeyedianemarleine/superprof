# MINPROF V15 · Mise en production

**État actuel** — Le code et le client Web sont compilables. Aucun domaine public, prestataire SMS ou compte marchand n’a été activé lors des contrôles. La création d’un compte client demande une preuve SMS réelle. Sur une installation sans offres, la recherche reste vide.

## 1. Comptes et accès à préparer

| Service | Lien de configuration | À renseigner |
|---|---|---|
| Serveur Django et Celery | [Créer un serveur Linux chez Scaleway](https://console.scaleway.com/) ou utiliser votre serveur Docker | Adresse IP, accès de déploiement et domaine de l’API |
| Domaine et HTTPS | [DNS Cloudflare](https://dash.cloudflare.com/) et [Caddy](https://caddyserver.com/docs/install) | Enregistrement DNS vers le serveur, ports 80 et 443. Caddy peut obtenir le certificat. |
| PostgreSQL | [Neon](https://console.neon.tech/) et [extensions PostGIS](https://neon.com/docs/extensions/postgis) ou PostgreSQL dédié | Base **neuve**, compte dédié, liaison TLS, extensions postgis et btree_gist |
| Redis | [Redis Open Source](https://redis.io/docs/latest/operate/oss_and_stack/install/) | Service dédié avec mot de passe, commandes Redis natives et bases 0 et 1. Une interface REST seule ne convient pas. |
| SMS obligatoire | [Application Android SMS Gateway](https://github.com/capcom6/android-sms-gateway/releases) et [serveur privé](https://docs.sms-gate.app/getting-started/private-server/) | Téléphone Android dédié, SIM, identifiants et URL HTTPS d’envoi finissant par /messages |
| E-mail facultatif | [Relais SMTP Brevo](https://app.brevo.com/settings/keys/smtp) ou [Postfix](https://www.postfix.org/documentation.html) | Domaine expéditeur authentifié, adresse, serveur, port, utilisateur et mot de passe SMTP |
| Paiement facultatif | [Jèko](https://www.jeko.africa/) et [authentification de l’API](https://developer.jeko.africa/docs/getting-started/authentication) | Compte marchand validé, clé privée, identifiant de clé, magasin et URL de retour. [Détails](jeko.md). |
| Client Web | [Importer le dépôt dans Vercel](https://vercel.com/new/clone?repository-url=https%3A%2F%2Fgithub.com%2Fgdeyedianemarleine%2Fsuperprof) ou [sélectionner le dépôt existant](https://vercel.com/new) | Configuration à la racine du dépôt, domaine de l’API et nom de son hôte |
| Compilations | [Variables GitHub Actions](https://github.com/gdeyedianemarleine/superprof/settings/variables/actions) · [Relancer Flutter](https://github.com/gdeyedianemarleine/superprof/actions/workflows/flutter.yml) | MINPROF_API_URL avec l’origine HTTPS publique de Django |
| Boutiques | [Google Play Console](https://play.google.com/console/) · [Apple Developer](https://developer.apple.com/programs/enroll/) · [App Store Connect](https://appstoreconnect.apple.com/) | Identifiants d’application définitifs, comptes développeur, signatures, politique de confidentialité, fiches et contrôles des boutiques |

Ces fournisseurs sont des possibilités de configuration. Aucun abonnement n’a été souscrit. Le logiciel de passerelle est libre. Les SMS, la carte SIM, les serveurs, les transactions et les boutiques peuvent être payants. Ne transmettre aucune clé, aucun code OTP et aucun mot de passe dans une discussion ou dans Git.

## 2. Préparer le serveur

Installer Docker avec Compose sur le serveur et placer le dépôt dans un répertoire privé. Utiliser une base distincte de toute ancienne installation, même si aucun compte d’essai n’y est visible. Les anciennes procédures pouvaient créer des comptes non marqués via des codes locaux. Aucun ancien compte n’a été supprimé ni migré.

Dans la console SQL de la nouvelle base, activer les extensions avec un compte autorisé.

```sql
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS btree_gist;
```

Sur le serveur, à la racine du dépôt, créer une seule fois le fichier privé. Conserver une copie chiffrée du secret Django séparément de la sauvegarde de la base. Il sert également au chiffrement de certaines données. Un remplacement sans migration peut les rendre illisibles.

```sh
umask 077
test ! -e .env.production && cp .env.production.example .env.production
chmod 600 .env.production
```

Utiliser le [modèle de configuration](../.env.production.example). Renseigner le secret Django avec au moins 50 caractères aléatoires, générés par un gestionnaire de secrets. Indiquer les noms DNS acceptés dans MINPROF_ALLOWED_HOSTS, séparés par des virgules et sans protocole. MINPROF_API_HOST désigne le seul nom de l’API utilisé par Caddy. Configurer DB_HOST, DB_NAME, DB_USER, DB_PASSWORD, DB_PORT et les paramètres TLS. Le mot de passe de base doit compter au moins 16 caractères.

REDIS_URL doit utiliser rediss pour un service distant, une authentification et un mot de passe de 16 caractères ou plus. Encoder les caractères spéciaux de l’URL. Laisser le chemin vide. Préférer Redis privé et dédié. Ne pas partager ce service avec les tests.

Configurer SMS_MODE=gateway, SMS_GATEWAY_URL, SMS_GATEWAY_USER et SMS_GATEWAY_PASSWORD. Le serveur privé doit être accessible en HTTPS depuis Django. Pour l’e-mail, activer MINPROF_SMTP_EXTERNAL uniquement après avoir renseigné les variables SMTP et MINPROF_EMAIL_FROM. Pour Jèko, laisser JEKO_ENABLED à 0 tant que les accès marchands ne sont pas validés. Aucun transfert, remboursement ou reversement réel automatique n’est activé.

## 3. Initialiser sans exemples

Les commandes suivantes s’appliquent à une base neuve. L’image filtre les scripts de peuplement de test. Le contrôle de base refuse les comptes, indicateurs de couverture ou secteurs marqués comme fictifs. Il ne supprime aucune ligne.

```sh
docker compose -f compose.production.yaml config -q
docker compose -f compose.production.yaml build
docker compose -f compose.production.yaml run --rm --no-deps api python manage.py check --deploy
docker compose -f compose.production.yaml run --rm --no-deps api python manage.py migrate
docker compose -f compose.production.yaml run --rm --no-deps api python manage.py check_launch --database-only
docker compose -f compose.production.yaml run --rm --no-deps api python manage.py import_subjects
docker compose -f compose.production.yaml run --rm --no-deps api python manage.py check_integrations
docker compose -f compose.production.yaml up -d
```

Le catalogue de 13 matières reprend des intitulés normalisés des progressions du secondaire de la [DPFC ivoirienne](https://dpfc-ci.net/). L’import ne réactive pas les matières désactivées. L’administrateur peut en ajouter depuis Catalogue. Les informations de la [Banque mondiale et de l’UNESCO](https://data.worldbank.org/country/cote-divoire) sont des indicateurs nationaux. Les [sources géographiques](catalogues-civ.md) sont indicatives, notamment à Grand-Lahou.

Exécuter chaque commande dans un terminal privé et saisir un numéro professionnel réel distinct à chaque invite. Attribuer les accès à des personnes habilitées. La commande ne transforme pas un client en administrateur.

```sh
docker compose -f compose.production.yaml exec api python manage.py provision_staff admin
docker compose -f compose.production.yaml exec api python manage.py provision_staff verifier
docker compose -f compose.production.yaml exec api python manage.py provision_staff support
docker compose -f compose.production.yaml exec api python manage.py refresh_education
docker compose -f compose.production.yaml exec api python manage.py check_launch
docker compose -f compose.production.yaml exec api python manage.py check_services
```

Attendre la première exécution Celery et l’initialisation des signatures antivirus avant les contrôles. Conserver une seule instance du service jobs avec son ordonnanceur intégré. Le contrôle ClamAV analyse une chaîne inoffensive. Une panne bloque les dépôts et consultations de pièces. Le contrôle de configuration SMS ne garantit pas la livraison opérateur.

## 4. Exposer le Web et les applications

Le serveur ASGI écoute uniquement sur le port 3000 de l’interface locale de l’hôte Docker. Installer Caddy sur cet hôte, configurer MINPROF_API_HOST dans l’environnement du **service Caddy**, puis intégrer [la règle de proxy](../infra/Caddyfile) à sa configuration. Restreindre l’accès au serveur en amont de Caddy. La confiance dans X-Forwarded-Proto suppose un proxy qui remplace cet en-tête. Garder PostgreSQL, Redis et ClamAV privés. Tester la redirection HTTP vers HTTPS et le certificat. Ne demander le préchargement HSTS que si tous les sous-domaines sont prêts.

Dans Vercel, importer le dépôt, profil Other et racine du dépôt. Définir MINPROF_API_URL avec l’origine HTTPS de Django sans chemin ni barre finale et MINPROF_VALIDATED_HOST avec le même nom DNS sans protocole. Garder les secrets du serveur hors de Vercel et de Flutter. Protéger la prévisualisation. Le [relais Vercel](vercel.md) transmet le trafic HTTP. Les notifications Web utilisent le repli HTTP de 15 secondes si le WebSocket n’est pas disponible. PostgreSQL/PostGIS, Redis, ASGI et Celery nécessitent une infrastructure distincte.

Dans les variables du dépôt GitHub, renseigner MINPROF_API_URL puis relancer le workflow Flutter. Sans domaine configuré, seul le Web est construit. Les sorties mobiles de cette chaîne sont un APK de développement et une application iOS non signée. Préparer séparément les versions de distribution signées, les identifiants définitifs et les déclarations des boutiques.

## 5. Autoriser l’ouverture après vérification

- Confirmer la réception d’un SMS sur une ligne autorisée, la déconnexion, la reconnexion et l’expiration des codes. Ne jamais publier les journaux de livraison.
- Vérifier le dépôt et le contrôle d’une pièce avec consentement, les notifications, la restriction des coordonnées avant accord et la révocation des accès internes.
- Vérifier les secteurs réellement desservis, les horaires et tarifs saisis par les répétiteurs. Une zone géographique ne prouve pas l’existence d’une offre.
- Valider les obligations de protection des données, la conservation, les sauvegardes chiffrées, une restauration isolée et les alertes d’exploitation. Préparer une procédure d’assistance.
- Contrôler sur appareils Android et iOS physiques le GPS, les permissions et l’arrêt du suivi. Séparer la décision d’activer le paiement de celle d’ouvrir la recherche.

[Rapport de vérification](supervision15.md)
