# MINPROF V13 · Validation des six modules

Les contrôles portent sur le code serveur 3c7a77a et Flutter bb68ab9. Toutes les données de recette sont fictives. Aucun mouvement d’argent réel n’a été déclenché.

## Résultats et limites

| Module | Parcours et contrôle effectué | Limite avant ouverture |
|---|---|---|
| F51 · Remboursements | Le parent vérifié peut demander un remboursement sur un encaissement Jèko vérifié. Dans Finances, l’administrateur consulte les demandes et peut motiver un refus. Les tests couvrent deux demandes simultanées, le plafond disponible, les droits et les litiges. | Les confirmations passent par une interface interne testée avec des preuves simulées. La connexion au prestataire pour exécuter et confirmer un remboursement reste à réaliser. |
| F52 · Revenus | Dans Bilan, le répétiteur voit le brut, les litiges, les remboursements, les commissions confirmées, le net versé et le solde non affecté en XOF. Les tests contrôlent le bénéficiaire, les montants et la réutilisation d’une preuve. | Aucun taux de commission présumé. Les chiffres à zéro de la [capture enseignant](v13-earnings.png) concernent le compte de démonstration. Les reversements réels restent désactivés. |
| F55 · Fiches | Le texte reste disponible. PDF, PNG et JPEG passent par analyse, réencodage et nouvelle analyse. Les tests vérifient les fichiers refusés, la perte d’accès pendant le traitement, la panne du scanner et le téléchargement privé à usage unique pendant 60 secondes. | Le dialogue ClamAV a été simulé. Les fichiers binaires sont refusés sans scanner disponible. Aucune reconnaissance des coordonnées inscrites dans les pixels. |
| F58 · Forfaits | Dans Bilan, le parent sélectionne un enfant et une matière. Le [forfait de démonstration](v13-package.png) compte quatre séances sur 28 jours. Une validation parentale décompte une unité. Deux validations concurrentes ne peuvent consommer deux fois la dernière unité. Le remboursement intégral confirmé la restitue une seule fois, même en plusieurs paiements. | Ce suivi ne réserve aucun créneau, ne prélève aucun montant et ne se renouvelle pas. La clôture conserve les cours existants. |
| F59 · Villes | Abidjan et Bouaké ont des instances séparées. Les tests vérifient la configuration, la recherche locale et les refus hors zone. Deux contrôles ont été rejoués avec la configuration Bouaké. | Le point Bouaké Centre est indicatif. Les zones, les offres et les tarifs du pilote restent à valider sur place. |
| F60 · Langues | Dans [Compte](v13-english.png), choisir English puis Lessons. Chromium a vérifié le même identifiant de session et le solde de quatre séances. Flutter vérifie aussi la conservation des réservations. | Traduction partielle de la navigation et des titres. Des contenus pédagogiques, erreurs et écrans financiers restent en français. Le choix est temporaire. |

Les contrôles serveur sont regroupés dans test_settlements.py, test_packages.py, test_material_scan.py et test_territories.py sous apps/services/api/core. La suite complète a réussi avec 263 tests Django sur PostgreSQL/PostGIS et Redis, puis 138 tests Flutter. L’analyse Dart et la compilation Flutter Web ont réussi. Suivre les compilations mobiles dans [GitHub Actions](https://github.com/gdeyedianemarleine/superprof/actions/runs/49408391288).

## Mise à niveau et confidentialité

Installer les dépendances actualisées de l’API puis appliquer les migrations 0020 et 0021 avec `python manage.py migrate`. Sauvegarder la base avant la mise à niveau. Les justificatifs financiers ne doivent jamais être confirmés à partir d’une déclaration du client.

Pour les documents, limiter chaque binaire à 1 Mio avant et après traitement, chaque PDF à 20 pages et chaque image à 8 mégapixels. Éviter toute coordonnée personnelle sur les fiches, y compris manuscrite. Activer le profil Compose `scan` avec `MINPROF_CLAMAV_HOST=clamav` et le port interne 3310. Vérifier les signatures à jour, la disponibilité du service et les refus sur panne avant ouverture. Les configurations Compose par défaut et avec ce profil ont passé `docker compose config -q`.

## Rejouer le pilote dans Chromium

Utiliser une base PostgreSQL/PostGIS de test vide nommée minprof_bouake_ui13 et un Redis de recette. Préparer le build Web et installer Playwright et Chromium. Depuis apps/services/api, lancer les commandes suivantes.

```sh
export MINPROF_CITY=bouake DB_NAME=minprof_bouake_ui13 MINPROF_ENV=test
python manage.py migrate
python manage.py demo
uvicorn core.asgi:application --host 127.0.0.1 --port 3213 --no-access-log
```

Dans un second terminal, lancer `python tests/pilot13_web.py` depuis la racine. Le script contrôle deux sessions de démonstration à 390 × 1 040 pixels. À la première exécution, il crée le forfait. Les exécutions suivantes relisent le solde.

Avec Compose, utiliser un projet séparé `-p minprof-bouake`, `MINPROF_CITY=bouake` et `MINPROF_DATABASE=minprof_bouake_demo`. Prévoir des ports Web et Mailpit distincts, des secrets propres à chaque ville et des services isolés. Ne jamais réutiliser la base d’Abidjan.
