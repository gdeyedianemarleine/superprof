# Hébergement Web de MINPROF

## Corriger une erreur de commande introuvable

Dans les paramètres **Build and Deployment** du projet, conserver **Root Directory** sur `apps` ou sur la racine du dépôt. Les deux répertoires ont leur propre point d’entrée et produisent leur propre sortie. Le dossier `apps` fonctionne même si les fichiers extérieurs sont exclus. Choisir **Other**. Désactiver les surcharges de **Build Command**, **Install Command** et **Output Directory**. La configuration versionnée appelle `node build-web.mjs` et génère `.vercel/output`. Si une commande personnalisée est indispensable, indiquer `node build-web.mjs`.

Vérifier les variables de l’environnement ciblé avant de lancer le dernier commit de main. Le journal doit afficher la nouvelle commande. Un redéploiement de l’ancien commit peut reprendre l’ancienne configuration. La compilation vérifie les deux variables avant de télécharger Flutter. Seul un environnement disposant déjà du SDK exact doit définir FLUTTER_ROOT.

Si les deux variables sont absentes, le site compile un accueil de préouverture sans formulaire ni envoi de données. Les requêtes API sont fermées. Une configuration partielle ou invalide bloque la compilation. Pour activer les connexions, renseigner les deux variables dans Vercel et redéployer.

Le fichier `apps/minprof-web.tgz` contient les ressources Flutter et les deux versions du programme principal. La commande vérifie l’empreinte des sources, des dépendances et de la révision Flutter avant réutilisation. En cas de changement, le SDK est utilisé pour reconstruire le client. Le fichier de configuration du relais est toujours créé sur Vercel, sans inclure les valeurs de déploiement dans l’archive.

## État

Le dépôt prépare une application Flutter Web pour [Vercel Build Output API v3](https://vercel.com/docs/build-output-api). Il reste à associer un compte Vercel et une origine Django de production. Aucun site n’a été publié pendant cette recette.

Le frontal reçoit les requêtes sur son propre domaine. Les requêtes HTTP sous `/api/v1/` sont transmises à Django via HTTPS. La configuration exclut l’accès direct à la connexion de démonstration, demande aux caches de ne pas conserver les réponses de l’API et réserve la géolocalisation au site lui-même. La même protection doit être appliquée sur Django, notamment en cas d’accès direct depuis un téléphone.

Le serveur Django complet reste à héberger séparément. Il utilise les bibliothèques natives GeoDjango, PostgreSQL avec PostGIS, Redis, un processus ASGI persistant et des tâches Celery. Le [profil de production](production.md) refuse de démarrer avec des accès incomplets. Vercel ne sert pas le canal WebSocket `/events` de ce projet. Le navigateur doit alors actualiser les données par HTTP, avec un délai possible. Pour un flux continu, utiliser un frontal disposant d’un proxy WebSocket et d’un serveur ASGI permanent.

## Recette locale

Depuis la racine du dépôt avec Node 22 ou 24 et Flutter 3.35.7, vérifier le script puis construire le site.

```sh
node --check build-web.mjs
(
  cd apps/flutter
  flutter pub get --enforce-lockfile
  flutter build web --release --no-pub --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none
)
node infra/vercel-test.mjs
```

Les tests locaux vérifient les origines rejetées, les routes et en-têtes générés, puis l’export du site compilé dans un dossier temporaire. Le domaine example.org est utilisé uniquement dans la simulation locale. Aucune requête n’y est envoyée. Le schéma public [vercel.json](https://openapi.vercel.sh/vercel.json) a permis de vérifier la structure de la configuration et des routes. La compilation distante et les réponses du CDN restent à éprouver.

## Avant une mise en ligne

1. Préparer une instance Django de recette isolée. Valider les secrets, les droits, les prestataires, les migrations, les sauvegardes et les procédures de suppression avant toute ouverture. Supprimer les connexions fictives et l’affichage des codes de démonstration sur toute origine publique. Ne jamais publier l’environnement local.
2. Définir des domaines autorisés explicites. Vérifier que Django reconnaît HTTPS uniquement derrière un proxy approuvé qui remplace les en-têtes transférés. Contrôler les cookies Secure, HttpOnly et SameSite, l’absence de cache sur les routes authentifiées et la suppression des coordonnées et jetons dans les journaux du proxy.
3. Dans Vercel, importer le dépôt depuis sa racine avec le profil Other et la protection des déploiements activée. Conserver les commandes de vercel.json et laisser le répertoire de sortie sans surcharge. Utiliser deux origines distinctes pour les environnements Preview et Production.
4. Dans chaque environnement, définir `MINPROF_API_URL` avec l’origine HTTPS de Django sans chemin ni barre finale. Définir `MINPROF_VALIDATED_HOST` avec le nom d’hôte correspondant, sans protocole. Cette seconde valeur vérifie la cohérence de configuration sans authentifier le propriétaire du domaine. Vérifier son contrôle et son certificat avant utilisation. Aucun secret Django, Jèko ou SMS n’est requis pour compiler le frontal.
5. Ouvrir un déploiement Preview protégé. Contrôler les requêtes GET avec paramètres, POST, cookies, refus de la démo, repli HTTP des alertes et deux comptes indépendants. Tester l’autorisation puis le refus du GPS sous Safari et Chrome. Vérifier la séparation des sessions sur la même route et l’absence de cache partagé. Publier après validation de ces contrôles.

Pour les applications mobiles, la variable GitHub Actions `MINPROF_API_URL` doit viser le serveur HTTPS accessible aux clients mobiles. Les versions de test Android et iOS du workflow actuel ne constituent pas des publications sur Google Play ou l’App Store.
