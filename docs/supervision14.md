# MINPROF V14 · Localisation et pilotage des cours à domicile

## Trouver un répétiteur

Dans Explorer, choisir **Me situer**, puis saisir un lieu ou autoriser temporairement le GPS. Dans Disponibilité, le répétiteur peut consulter le même répertoire sans diffuser sa présence. Les boutons de partage de disponibilité et de confirmation d’un lieu de cours restent distincts. Les coordonnées personnelles restent soumises aux règles d’accès après accord des parties.

Le GPS utilise le service de localisation d’Android, d’iOS ou du navigateur, avec permission. Aucune clé météo n’est nécessaire. Le téléphone transmet au serveur MINPROF une position arrondie au millième de degré. Le serveur consulte des données ouvertes locales, sans transférer la position à un service cartographique externe ni l’enregistrer comme domicile. Les recherches par nom fonctionnent sans autorisation GPS.

Le suivi sur cet écran s’arrête après cinq minutes, en arrière-plan, à la fermeture ou quand l’utilisateur lance une recherche manuelle. Le filtre de déplacement est réglé à 50 m. Les appels de résolution sont espacés d’au moins deux secondes. Une mesure vieille de plus de 45 secondes ou imprécise de plus de 500 m est rejetée. La latence réelle dépend du téléphone et du réseau.

### Ce qu’indique Grand-Lahou

Le [répertoire national](catalogues-civ.md) réunit 12 072 points GeoNames et 712 points OpenStreetMap, dont au total 261 quartiers et 470 sous-quartiers indicatifs. Ces 12 784 références peuvent comporter des doublons. Le jeu de 1 219 polygones administratifs de niveau 8 comporte 1 205 tracés incertains. Un tracé géométriquement valide ne certifie pas la commune légale.

Le [test de localisation](v14-gps.png) envoie les coordonnées simulées de Grand-Lahou. La ville proche est Grand-Lahou dans GeoNames. Le périmètre provisoire d’OpenStreetMap situe ce point à Lahou-Kpanda. L’interface signale cet écart. Le quartier reste à préciser. Les 38 mètres affichés mesurent la distance entre la position arrondie et le repère du répertoire. Il reste à contrôler les découpages avec les collectivités et à tester le GPS sur le terrain.

## Ouvrir un secteur

1. Dans le tableau de bord administrateur Web, ouvrir [Secteurs](v14-secteurs.png). Rechercher le nom du lieu, vérifier la région et le point de référence. Les localités homonymes portent un identifiant distinct.
2. Préciser si nécessaire le quartier et le sous-quartier avec des noms publics vérifiés. Ne saisir aucune donnée de famille. Confirmer l’ouverture après validation de la desserte. Un secteur ajouté conserve le centre du repère sélectionné. Les libellés saisis ne déplacent pas ce centre.
3. Après actualisation du profil, le répétiteur peut sélectionner le secteur dans une offre. Le parent le retrouve dans le choix du lieu. La confirmation d’une adresse applique le rayon de 5 km autour du point de référence, y compris dans un secteur ajouté. Les simulations et les comptes réels ont des catalogues de secteurs ajoutés séparés.
4. Suspendre un secteur ajouté retire les nouvelles offres de la recherche en conservant les cours déjà réservés. Le journal enregistre les décisions. Les secteurs de base sont définis au niveau de l’instance.

Pour une instance dédiée à Grand-Lahou, utiliser `MINPROF_CITY=ci2288105` avec une nouvelle base `DB_NAME=minprof_ci2288105_demo`. Avec Compose, renseigner `MINPROF_DATABASE` pour cette base. Ce mode sépare les comptes et les historiques. Pour gérer plusieurs lieux depuis la même instance, utiliser le tableau Secteurs.

## Guide et notifications

Le [guide animé](v14-guide.png) en haut de l’écran présente les parcours par rôle. Chaque étape propose un accès direct à la rubrique correspondante. Les animations tiennent compte du réglage de réduction des mouvements.

La cloche affiche les 50 derniers événements de la session. Après validation d’une transaction, un signal privé passe par Redis et le WebSocket. Le client recharge les données avec authentification. En cas de déconnexion, il réessaie et utilise le repli HTTP toutes les 15 secondes. Le statut de lecture est local à la session. Aucun envoi système hors application.

## Validation et publication

Les 280 tests Django, les 153 tests Flutter et les trois tests du relais Vercel ont réussi localement. L’analyse Dart et le build Flutter Web ont réussi. Les deux parcours Chromium ont été rejoués sur le build final. Le test du sélecteur utilise 10 000 noms de secteurs générés pour vérifier le rendu à la demande. Les 13 contrôles ciblés de géographie et de contrat ont également réussi sur une instance dédiée à Grand-Lahou.

Appliquer la migration 0022 avec `python manage.py migrate`. Les [87 chemins OpenAPI](openapi.json) incluent la recherche, le géocodage inverse et la gestion des secteurs. Les tests vérifient les permissions, l’isolement des données de recette, les homonymes, les modifications concurrentes par version et le refus d’un point éloigné. Les contrôles des polygones couvrent les frontières, les enclaves et les chevauchements.

Pour rejouer les parcours Web, compiler Flutter avant de démarrer le serveur. Employer une base PostgreSQL/PostGIS de recette vide, Redis, Chromium et Playwright. Dans apps/services/api, exécuter les commandes suivantes.

```sh
export MINPROF_ENV=test DB_NAME=minprof_ui14
python manage.py migrate
python manage.py demo
uvicorn core.asgi:application --host 127.0.0.1 --port 3214 --no-access-log
```

Depuis la racine, lancer `python tests/pilot14_web.py` dans un autre terminal. Le test utilise deux comptes de démonstration, à 390 pixels pour le parent et 1 280 pixels pour l’administration.

La [configuration Vercel](vercel.md) prépare Flutter Web et le relais HTTP vers une origine Django distincte. Elle ne déploie ni PostgreSQL/PostGIS, ni Redis, ni les processus ASGI et Celery. Le profil de production Django reste verrouillé. Le diagnostic local indique SMS simulé, e-mail et Jèko désactivés. Aucune transaction réelle, publication en boutique ou mise en ligne n’a été effectuée.

Les [compilations GitHub Actions](ci.md) produisent des fichiers de test. En l’absence de domaine HTTPS configuré, la cible mobile est désactivée. Pour une diffusion publique il faut un backend opérationnel, la signature de distribution Android et iOS ainsi que les comptes Google Play Console et Apple Developer. Les écrans internes sont réservés au Web dans les clients fournis. L’en-tête mobile ne constitue pas une preuve d’identité, les rôles et autorisations restent contrôlés côté serveur.
