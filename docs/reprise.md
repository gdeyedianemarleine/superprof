# Reprise du projet

## Passage à la V15

Utiliser exclusivement la [procédure de production](production.md). Les versions ci-dessous décrivent des recettes historiques. Ne pas réutiliser les anciens volumes, identités ou secrets locaux.

## Passage à la V14

Appliquer la migration 0022, inclure les trois fichiers civ_*.json et redémarrer les processus ASGI et Celery. [Vérifier les parcours puis la séparation des secteurs](supervision14.md). Les [conditions de déploiement](vercel.md) restent à remplir.

## Passage à la V13

Actualiser les dépendances API, appliquer les migrations 0020 et 0021 et contrôler la configuration du scanner. Voir la [recette V13 et la séparation des bases par ville](supervision13.md).

## Passage à la V12

Appliquer les migrations 0018 et 0019 et vérifier la tâche périodique de disponibilité. [Procédure et recette isolée](supervision12.md).

## Passage à la V11

Sauvegarder PostgreSQL. Dans `apps/services/api`, lancer `python manage.py migrate` pour appliquer `0016_reschedule` et `0017_assessment`. Les réservations existantes commencent sans proposition de report et sans évaluation chiffrée. Relancer ASGI, Celery et le planificateur unique, servir la compilation Flutter, puis vérifier `python manage.py check_services` après le premier nettoyage. La génération d’un justificatif relit une confirmation existante. Elle n’active aucun connecteur de paiement. [Recette des séances](supervision11.md).

## Passage à la V10

Sauvegarder la base, puis lancer `python manage.py migrate` dans `apps/services/api`. Les migrations `0014_favorites` et `0015_coverage` créent des tables vides. Relancer ASGI, le worker et son planificateur unique. Servir le nouveau client Flutter. Après le premier passage de la tâche périodique, vérifier `python manage.py check_services`. En Compose, `bash infra/check.sh` intègre ce contrôle. Voir [les alertes et la recette V10](supervision10.md).

## Mise à jour des tableaux de bord

Sauvegarder la base. Dans `apps/services/api`, exécuter `python manage.py migrate` jusqu’à `0013_home_lessons`. Relancer ASGI, le worker Celery et le planificateur périodique, puis servir la nouvelle compilation Flutter. Garder une seule instance du planificateur. Vérifier le passage de `core.tasks.cleanup` pour la réattribution des dossiers.

Avec la [passerelle SMS](sms.md) configurée, un opérateur habilité peut créer un nouveau compte interne dédié avec `python manage.py provision_staff admin`, `support` ou `verifier` comme unique argument de rôle. Saisir deux fois le numéro professionnel dans le terminal. La commande refuse un numéro déjà inscrit. La connexion dans **Espace du personnel** exige une vérification SMS. Isoler le pilote et la production dans des bases et des caches distincts. [Contrôles et limites](supervision9.md).

## État constaté le 14 décembre 2026

Aucun dépôt initial. Le code a été créé dans cet espace à partir du cahier et de la démo. Le scénario local de Cocody est exécutable. Le serveur Cloud actif utilise PostgreSQL et Redis en conteneurs, avec ASGI, Celery et la simulation lancés sur l’hôte. Une seconde pile Compose de recette a été vérifiée séparément puis arrêtée. La construction derrière le proxy Cloud a nécessité le montage temporaire du certificat de confiance du système comme secret BuildKit ca, sans le copier dans l’image.

Contrôles initiaux réussis sur l’image Python 3.12 Debian Trixie avec GDAL 3.10 ou ultérieur, 15 tests API, zéro alerte Django et contrôle du worker et des retards. Les deux migrations ont été jouées. Les tests Flutter et l’intégration Web sont décrits dans recette.md. Une requête GET me sans cookie renvoie normalement 401 au premier lancement de la démo avant l’ouverture de la session fictive. La diffusion de fichiers statiques via WhiteNoise sous ASGI produit un avertissement de conversion de flux. Prévoir un serveur statique dédié pour les fichiers volumineux.

## Deuxième itération

Les migrations 0003 et 0004 ont été appliquées depuis 0002 et sur une base vierge. Voir [la recette](recette.md) et [le suivi des modules](supervision.md). Le contrat [OpenAPI](openapi.json) recense 35 chemins. La documentation détaillée des corps de requêtes reste partielle.

La commande de développement `MINPROF_ENV=test python manage.py benchmark` a effectué 30 recherches séquentielles parmi 1 001 candidats sur une base isolée. Médiane de 218,6 ms et p95 de 533,9 ms, pendant d’autres vérifications sur la même machine. Ce relevé local ne permet pas de conclure sur les performances sous charge.

## Troisième itération

Le contrat comprend maintenant 40 chemins. Pour mettre à jour une base de démonstration existante, exécuter `python manage.py demo` depuis apps/services/api pour ajouter le compte d’administration. Aucune nouvelle migration. Voir [le rapport de contrôle](supervision3.md) et [les mesures sous charge](charge.md). Les 520 requêtes du banc concurrent ont un périmètre différent des 30 recherches séquentielles de l’itération précédente. Les mesures ne sont pas directement comparables.

## Quatrième itération

Appliquer les migrations 0005 puis 0006 avec `python manage.py migrate` dans apps/services/api et redémarrer le serveur et les workers avec une seule instance Beat. Une base neuve et la base pilote précédemment en 0004 ont reçu les deux migrations. Le traitement périodique reprend les dossiers en quarantaine. Les [45 chemins API](openapi.json) incluent la modération et la vue nationale. L’import externe est explicite et se fait par `python manage.py refresh_education`. Consulter [les conditions d’utilisation et limites](donnees-education.md).

## Cinquième itération

La migration 0007 ajoute une version propre à chaque agenda, initialisée à 1. Reconstruire le client et le serveur ensemble. Les anciens clients qui écrivent sans version doivent être mis à jour. Les requêtes PUT de l’agenda utilisent maintenant `calendar_version` de GET me dans le champ `version`. La lecture des suggestions utilise la session de recherche privée. [Recette indépendante](supervision5.md) · [Préparation Android](android.md) · [Notices de consentement](consentements-v1.md).

## Sixième itération

Appliquer les migrations 0008 et 0009 avec `python manage.py migrate`, puis redémarrer ASGI et le worker Celery. La mise à niveau depuis 0007 et la création d’une base de test vierge ont été vérifiées. Le [contrat OpenAPI](openapi.json) recense 54 chemins.

- `applications.py` chiffre le brouillon sur le serveur et compare sa version avant l’envoi. Une sauvegarde concurrente périmée reçoit HTTP 409. La soumission retire le contenu sauvegardé et conserve le compteur. Les saisies en attente sur un appareil hors ligne ne survivent pas à sa fermeture.
- `profiles.py` contrôle la session et la présence de l’offre dans les résultats autorisés. Le calcul du prix est commun à l’aperçu et à la publication.
- `message_cases.py` restreint la lecture des pièces à l’agent affecté. La tâche de nettoyage réattribue les dossiers en attente. Les messages en cours de revue ou encore masqués échappent à la purge ordinaire à 90 jours après clôture. Fixer les délais de recours et de conservation avant toute collecte réelle.

## Septième itération

Appliquer la migration 0010 avec `python manage.py migrate`, puis redémarrer ASGI et le worker Celery avec son ordonnanceur. La migration identifie l’auteur des anciennes annulations lorsque le journal le permet. Les anciens litiges sans catégorie conservent leur traitement générique. Le contrôle des pièces et le refus des combinaisons non enseignées changent le comportement de l’API. Mettre à jour le client et le serveur ensemble. Les anciens clients qui envoient uniquement `checked: true` ne peuvent plus approuver un dossier.

Consulter [la supervision](supervision7.md) et [les parcours](guides.md). Les frais d’annulation nuls et le délai de grâce de quinze minutes relèvent du pilote. Confirmer leur application sur le terrain avant tout déploiement.

## Huitième itération

Appliquer les migrations 0011 et 0012, puis redémarrer ASGI et Celery avec Beat. Le contrat OpenAPI expose 58 chemins. Compose ajoute Mailpit et transmet les variables de connexion au serveur concerné. Le simulateur ne reçoit ni clé marchande ni identifiants de passerelle. Les paramètres par défaut n’envoient rien à l’extérieur.

Depuis le dossier `apps/services/api`, exécuter `python manage.py check_integrations` dans l’environnement du serveur API. Avec Compose, utiliser `docker compose exec api python manage.py check_integrations`. Cette commande vérifie les modes et la présence des paramètres nécessaires. Elle ne révèle aucun identifiant, ne teste pas la validité des clés et ne contacte aucun prestataire. Une configuration demandée mais incomplète produit un code de sortie non nul.

Toute connexion externe exige un environnement isolé des comptes de démonstration, des bases et caches distincts, une clé `DJANGO_SECRET` générée aléatoirement et conservée dans un gestionnaire de secrets. Le serveur rejette les clés courtes ou manifestement faibles en mode externe. La clé protège aussi les données chiffrées du pilote. Ne jamais la remplacer sur une base existante sans procédure de migration des données et de révocation des sessions. Les comptes fictifs et leurs sessions sont refusés en mode externe. Ne pas utiliser les commandes de peuplement ou le simulateur pour un essai réel.

## Prochain chantier

1. Isoler l’accès de démonstration dans une distribution distincte. Tester la passerelle SMS avec une ligne dédiée et confirmer la livraison avec l’opérateur. Prévoir une procédure en cas de perte de la ligne, puis ajouter un second facteur pour le personnel, rotation et renouvellement de session, CSRF standard, contrôle des pièces et politique de rétention. Désactiver le simulateur avant toute expérimentation hors environnement fictif. Ne pas lever le verrou de production durant ces travaux.
2. Fermer les écarts P0 de recette.md. En priorité, tester l’inférence de position, limiter les abonnements par origine, vérifier les points et secteurs, dédupliquer les flux GPS, évaluer le renouvellement du flux après expiration et les références privées temporaires. Évaluer le curseur sous changements simultanés, la diffusion Redis par zone et le recalcul incrémental. Le WebSocket courant réutilise la session et pousse un état complet toutes les trois secondes.
3. Compléter le routage déclaratif, la navigation arrière, les essais d’historique long, l’accessibilité, les pages de modération, la pagination du journal, la gestion des zones et le traitement effectif des demandes de confidentialité. Les vues utilisent des onglets et des feuilles modales. Le contrôle d’accès est côté serveur. Le serveur Django reste un module pilote à subdiviser avant extension. Le contrat OpenAPI par route doit être enrichi de schémas et vérifié automatiquement contre Dart.
4. Réaliser les tests sur Android et iOS, le test de charge de 30 minutes avec 200 recherches simultanées et 35 mesures par seconde, les vérifications de perte et reprise réseau, l’exercice de sauvegarde chiffrée et le contrôle du rejeu des alertes. Prévoir authentification et chiffrement des sauvegardes, validation légale en Côte d’Ivoire et recette terrain.
5. Les connecteurs SMS et Jèko sont livrés sans accès marchand, matériel dédié ni validation en conditions réelles. Le routage et les notifications système restent à intégrer. Les lots P1/P2 restent suspendus à la validation P0, selon le cahier. Aucun débit, transfert ou remboursement réel ne doit être tenté.

## Décisions à confirmer

Commune et secteurs du pilote, liste des justificatifs, vérificateurs autorisés, frais, politique d’absence et d’annulation, règles d’assistance, budget et choix des prestataires. L’exemple utilise l’annulation sans frais avant le cours et un règlement direct entre adultes.
