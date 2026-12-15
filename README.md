# MINPROF · Cours à domicile en Côte d’Ivoire

Version de développement locale en français. Les données d’exemple, les comptes en accès direct, le GPS du simulateur, le code SMS affiché à l’écran et le schéma cartographique sont fictifs. Utiliser uniquement des données de test. Aucun envoi de SMS, encaissement, publication ou accès à une base réelle.

![Recherche à Cocody](docs/explorer.png)

## Quatorzième itération

Les familles et répétiteurs disposent d’une recherche nationale, du GPS sur accord et d’un guide animé. Les administrateurs Web peuvent ouvrir des secteurs et consulter les décisions dans le journal. Voir [la recette de Grand-Lahou](docs/supervision14.md), les [sources géographiques et leurs limites](docs/catalogues-civ.md) et la [préparation Vercel](docs/vercel.md).

## Treizième itération

Le parent suit les séances par enfant et par matière. Les tableaux de bord distinguent les demandes de remboursement, les litiges et le net versé. Le pilote de Bouaké fonctionne sur une base dédiée. Voir les [six modules, captures et limites de validation](docs/supervision13.md).

## Douzième itération

- **Explorer** permet de [surveiller une recherche sans résultat](docs/v12-alerte.png) sans réserver.
- **Séances** permet de [partager des fiches pédagogiques privées](docs/v12-fiche.png) en texte UTF-8.
- **Bilan** distingue les règlements contestés. **Administration → Finances** permet de [rapprocher un relevé CSV](docs/v12-releve.png) et d’exporter les écarts.

[Guide, limites et tests de la V12](docs/supervision12.md)

## Onzième itération

- Depuis une séance confirmée à venir, la famille choisit ses [prochaines semaines](docs/v11-weekly.png) et [vérifie le total](docs/v11-review.png). Chaque nouvelle date attend l’accord du répétiteur.
- Les deux adultes peuvent [négocier un report](docs/v11-report.png). Le créneau initial reste confirmé jusqu’à l’accord.
- Après le cours, [Progression scolaire](docs/v11-scores.png) présente les notes et commentaires par matière et barème.
- Un justificatif téléchargeable est prévu après confirmation serveur d’un règlement Jèko. Les encaissements réels restent désactivés.

[Contrôles et limites](docs/supervision11.md) · [Guide des séances](docs/guides.md) · [Migrations](docs/reprise.md)

## Dixième itération

- **Explorer** permet de [comparer deux ou trois offres](docs/v10-compare.png) à domicile et durée identiques. Le cœur enregistre un profil dans les [favoris privés](docs/v10-favorites.png).
- **Compte → Mes données** permet de récupérer une copie JSON du compte après réponse de l’assistance et vérification par un nouveau code.
- **Administration → Couverture** indique les [recherches sans résultat](docs/v10-coverage.png) pour les groupes suffisamment nombreux. La synthèse signale les incidents détectés.

[Parcours, confidentialité et contrôles V10](docs/supervision10.md) · [Migration](docs/reprise.md)

## Neuvième itération

- **Bilan** rassemble les prochaines séances, les actions à effectuer, les dépenses de la famille ou les montants bruts du répétiteur et les progrès de l’élève.
- **Séances** permet au parent d’afficher les coordonnées du répétiteur après accord réciproque. Le domicile reste le lieu du cours. Seul le parent peut demander un avis sur une exception en ligne.
- **Administration** regroupe la synthèse, les finances, les utilisateurs et leurs droits, le catalogue, le journal et les indicateurs scolaires.

[Parcours et captures des trois espaces](docs/supervision9.md) · [Guide de prise en main](docs/guides.md) · [Installation et migration](docs/reprise.md)

## Huitième itération

- [GitHub Actions](https://github.com/gdeyedianemarleine/superprof/actions/workflows/flutter.yml) vérifie le client, puis compile le Web, Android et iOS. Voir [les cibles et la configuration mobile](docs/ci.md).
- **Compte → Adresse e-mail** permet de vérifier une adresse sur un compte personnel. Le serveur libre [Mailpit](https://github.com/axllent/mailpit) capture les messages locaux. [Configuration SMTP](docs/email.md).
- La [passerelle SMS Android auto-hébergée](docs/sms.md) prend en charge les codes de connexion, le changement de numéro et les demandes de confidentialité. La SIM et les SMS restent soumis au tarif de l’opérateur.
- Le [paiement Jèko](docs/jeko.md) reste désactivé. Le serveur calcule le montant depuis le devis et interroge le prestataire pour vérifier un règlement. Aucun bac à sable Jèko n’est disponible.
- [Trois séries éducatives de Côte d’Ivoire](docs/supervision8.md) sont disponibles sous **Administration → Éducation** avec les données de l’UNESCO publiées par la Banque mondiale.

Conserver le pilote en simulation. Les paramètres de [.env.example](.env.example) ne contiennent aucun identifiant marchand. Lire [les précautions de reprise](docs/reprise.md) avant de changer le mode de fonctionnement.

## Septième itération

- **Familles** — Choisir une zone de recherche, repérer les offres correspondantes et modifier les critères en cas de résultat vide.
- **Familles et répétiteurs** — Vérifier les frais avant une annulation et répondre à une déclaration d’absence.
- **Assistance** — Comparer les déclarations privées et reprendre les dossiers ouverts sans agent éligible.
- **Vérification** — Examiner les deux justificatifs à jour et la présentation avant de motiver une décision.

[Guide des parcours](docs/guides.md) · [Audit indépendant](docs/supervision7.md) · [État du pilote](docs/recette.md)

## Sixième itération

- **Famille** — [Comparer les tarifs par durée](docs/profil.png) sur le profil du répétiteur dans la recherche en cours.
- **Répétiteur** — [Reprendre un dossier enregistré](docs/dossier.png) et [vérifier le coût pour la famille](docs/apercu-offre.png) avant de publier une offre.
- **Messagerie** — Signaler un message, suivre la décision de l’assistance et exercer un recours. Le blocage du contact reste indépendant.

[Guide des parcours](docs/guides.md) · [Contrôles par module](docs/supervision6.md) · [État du pilote](docs/recette.md)

## Cinquième itération

- **Awa → Dossier, offres et agenda → Semaine et exceptions** permet de [préparer la semaine](docs/agenda.png), les pauses et les jours exceptionnels. L’application détecte un enregistrement effectué depuis un autre appareil.
- **Mariam → Voir le profil → Voir les créneaux** affiche [des propositions pour sept jours](docs/creneaux.png). Choisir un horaire relance la recherche sans envoyer de demande.
- **Compte → Consentements** permet de consulter et de modifier séparément les choix de localisation et de communication.

[Guide des parcours](docs/guides.md) · [Recette indépendante](docs/supervision5.md) · [Compilation Android](docs/android.md)

## Quatrième itération

- **Aminata → Administration → Éducation** donne accès aux [indicateurs nationaux](docs/education-web.png) de l’ISU via l’API de la Banque mondiale. [Sur mobile](docs/education-mobile.png) · [Sources, licence et actualisation](docs/donnees-education.md).
- **Mariam → Compte → Ajouter un lieu** permet une recherche sans GPS autour de [trois repères publics](docs/reperes.md). Le lieu du cours reste à confirmer.
- **Compte → Mes avis** permet de signaler un avis ou d’en demander le réexamen selon le rôle. L’assistance traite les dossiers dans **Modération des avis**. [Contrôles et réserves](docs/supervision4.md).

Les données éducatives nationales et les trois repères sont publics et sourcés. Les comptes, cours, paiements déclarés et exemples de position demeurent fictifs.

## Troisième itération

Le profil de démonstration **Aminata N. · Administration** donne accès au [catalogue](docs/catalogue.png) et au [journal filtrable](docs/journal.png). Les comptes créés par téléphone peuvent changer de numéro avec deux codes de simulation. Voir [les contrôles indépendants](docs/supervision3.md) et [le banc de charge](docs/charge.md).

## Suivi du pilote

[Guide de démonstration](docs/guides.md) · [Contrôles indépendants par module](docs/supervision.md) · [Recette fonctionnelle](docs/recette.md) · [Reprise technique](docs/reprise.md)

Le parent peut préciser un objectif avant le devis, consulter le bilan et choisir un rappel à sept jours. Une famille peut aussi chercher sans GPS, filtrer son historique, révoquer une session et signaler un problème à l’assistance.

## Démarrage rapide

Depuis un clone GitHub, installer Flutter 3.35.7 et compiler le client Web avant de lancer Docker. L’archive ZIP de livraison contient déjà cette compilation.

```sh
cd apps/flutter
flutter pub get
flutter build web --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none
cd ../..
```
 Installer Docker Desktop avec conteneurs Linux ou Docker Engine avec Compose v2. Depuis le dossier décompressé, dans PowerShell ou Bash, exécuter les mêmes commandes.

```sh
docker compose config -q
docker compose up --build --wait
docker compose ps
```

Ouvrir http://127.0.0.1:3000 dans deux profils de navigateur distincts. Les onglets d’un même profil partagent le cookie. Le premier affichage ouvre la démo de Mariam. Le menu de l’avatar change de compte. Pour tester l’accès par téléphone, choisir « Se déconnecter » puis le rôle, et saisir un numéro ivoirien fictif de dix chiffres commençant par 01, 05 ou 07. Le code local reste valide cinq minutes.

Le serveur lance automatiquement les migrations et le peuplement idempotent. Pour les relancer, contrôler et tester séparément, utiliser les commandes suivantes.

```sh
docker compose exec api python manage.py migrate
docker compose exec api python manage.py demo
docker compose exec api python manage.py check
docker compose exec api python manage.py makemigrations --check --dry-run
docker compose exec -e MINPROF_ENV=test api python manage.py test --noinput
docker compose restart simulator
docker compose logs --tail 40 jobs
docker compose stop
```

Pour repartir avec un volume **neuf** en conservant les précédents, arrêter la pile puis lancer `docker compose -p minprof2 up --build --wait`. Changer le suffixe à chaque nouvelle instance. Ne jamais utiliser les volumes du pilote pour tester. Les valeurs de .env.example sont facultatives en local. DB_PASSWORD et DJANGO_SECRET doivent rester stables après création du volume. Le chiffrement des repères et pièces dépend du secret. Utiliser WEB_PORT pour déplacer le port local.

## Recompiler le client

Versions utilisées avec succès sur Linux, Flutter 3.35.7, Dart 3.9.2, Python 3.12, Django 5.2.20, PostgreSQL 17 et PostGIS 3.5, Redis 7. Verrouillages dans apps/flutter/pubspec.lock et services/api/requirements.txt.

```sh
cd apps/flutter
flutter pub get
dart format lib test integration_test
flutter analyze
flutter test
flutter build web --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none
cd ../..
docker compose restart api
```

La version Web appelle l’API sur la même origine. Redémarrer le serveur après compilation pour recharger les fichiers statiques. Pour exécuter l’intégration Flutter Web sous Linux, conserver le serveur sur le port 3000, installer les dépendances Python verrouillées dans un environnement virtuel et Chromium dans /usr/bin ou définir CHROME. Le script substitue uniquement le JavaScript du test et interroge le pilote Flutter.

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r services/api/requirements.txt
cd apps/flutter
flutter build web -t integration_test/app_test.dart --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none --output=/tmp/integration
cd ../..
.venv/bin/python tests/integration_web.py
.venv/bin/python tests/web.py
.venv/bin/python tests/profile_web.py
.venv/bin/python tests/zones_web.py
.venv/bin/python tests/schedule_web.py
.venv/bin/python tests/admin_web.py
```

Le test ci-dessus s’arrête au devis. Pour vérifier aussi l’envoi, préparer une instance locale isolée avec les migrations, les données de démonstration et le simulateur actifs. Ajouter `--dart-define=BOOK_TEST=true` à la compilation du test et exécuter `MINPROF_TEST_ORIGIN=http://127.0.0.1:3102 .venv/bin/python tests/integration_web.py` en adaptant le port à cette instance. Ce parcours crée une demande fictive et vérifie sa présence dans Mes séances.

Sous Windows, les commandes équivalentes de préparation Python sont `py -3.12 -m venv .venv` et `.venv\Scripts\python.exe -m pip install -r services/api/requirements.txt`. Le contrôle Chromium fourni cible Linux. Les tests API via Compose fonctionnent sans Python installé sur Windows.

## Android et iOS

Les projets natifs sont générés. Compilation et GPS sur appareils restent à vérifier. Prévoir Android Studio, SDK Android compatible avec flutter doctor, JDK 17 et émulateur, ou sur macOS Xcode avec outils CLI, CocoaPods, simulateur et équipe de signature pour appareil physique. Employer une API de développement accessible en HTTPS depuis le terminal. Ne pas exposer les comptes de démo sur Internet. Remplacer le domaine exemple.

```sh
cd apps/flutter
flutter doctor -v
flutter devices
flutter run --dart-define=API=https://minprof.example
flutter test integration_test/app_test.dart --dart-define=API=https://minprof.example
flutter build apk --debug --dart-define=API=https://minprof.example
flutter build ios --simulator --dart-define=API=https://minprof.example
```

## Dossier de livraison

- [Guides des utilisateurs](docs/guides.md) et [recette détaillée](docs/recette.md)
- [Architecture, API et exploitation](docs/architecture.md), [contrat des routes](docs/openapi.json), [plan PostGIS](docs/plan.txt)
- [Suite des travaux et limites](docs/reprise.md) et [cahier d’origine](docs/cahier.md)

Le démarrage hors local et test est volontairement verrouillé. La recette est incomplète et le pilote ne doit pas recevoir de données réelles.
