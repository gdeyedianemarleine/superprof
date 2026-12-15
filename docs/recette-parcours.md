# Validation des parcours MINPROF

La [matrice des exigences](exigences.csv) rattache 589 exigences sur 715 à des travaux, parfois partiels. Elle recense 219 exigences administratives, 177 pour les répétiteurs et 193 pour les parents. Les 126 lignes « À examiner » restent à traiter. Le lien vers une suite de tests indique le module vérifié. La recette métier, l’accessibilité et les essais sur téléphone réel restent nécessaires.

Les [165 chemins](parcours.csv) incluent des onglets et des filtres partagés. Pour les essayer, ouvrir le chemin depuis le domaine de recette avec un compte du rôle indiqué, puis avec un autre rôle. Vérifier aussi le comportement après expiration de session et retour sur un appareil partagé.

## Prérequis pour une recette sans données fictives

1. Préparer une base de recette sans données personnelles dans [Neon](https://console.neon.tech/app/projects/patient-cell-39594757/settings?database=neondb). Vérifier le projet, la branche et les extensions PostGIS et btree_gist. Les migrations Django 0039 à 0044 ajoutent des structures vides. Contrôler la [reprise sur une copie distincte](reprise-postgresql.md).
2. Depuis `apps/services/api`, sur une branche neuve avec ces extensions et sans schéma MINPROF, utiliser l’URI directe privée de cette branche dans `NEON_DIRECT_URL`. Exécuter `python neon_setup.py audit-isolated`, puis `python neon_setup.py init-isolated` uniquement si l’audit confirme que le nouveau schéma est possible. L’initialisation crée le schéma, applique les migrations et importe le catalogue de matières. Refaire l’audit.
3. Pour une mise à niveau d’un schéma existant, ne pas le réinitialiser. Utiliser les [paramètres du serveur](vercel.md), dont `MINPROF_ENV=production`, `DATABASE_URL` de la branche de recette et `MINPROF_DB_SCHEMA=minprof`. Contrôler la cible dans la connexion Django avec `SELECT current_database(), current_schema()` avant toute écriture. Le résultat doit indiquer neondb et minprof. Vérifier `python manage.py migrate --plan` puis appliquer `python manage.py migrate` sur la copie. Vérifier `python manage.py showmigrations core` jusqu’à `0044_lesson_extensions`. Contrôler `python manage.py check_launch --database-only` et charger les matières si nécessaire avec `python manage.py import_subjects`.
4. Garder les variables dans le serveur privé et les [paramètres de Vercel](https://vercel.com/dashboard). Un déploiement Preview reste fermé par conception. Utiliser un hôte de recette privé distinct avec les mêmes contrôles d’accès. Vérifier [Redis](https://console.upstash.com/redis) avec TLS, ClamAV, la passerelle SMS et les comptes internes admin, assistance et vérification. Lancer les workers Celery et une seule instance de Beat sur un service persistant. Vercel ne les lance pas. Vérifier `python manage.py check_launch` avant toute ouverture.
5. Dans le Web administrateur, contrôler **État de la plateforme**, les alertes techniques et le journal. Utiliser des comptes de recette de titulaires consentants. Un compte parent et un répétiteur suffisent pour vérifier les masquages, mais les agrégats nécessitent davantage de participants.
6. Mettre en place les [paramètres de l’assistant](assistant.md) uniquement si le service a été validé. Il reste facultatif, avec une activation distincte par rôle.

## Parcours à vérifier par rôle

| Espace | Point d’entrée | Vérification |
| --- | --- | --- |
| Parent | Recherche et profils compatibles | Choisir l’élève, ses matières, son niveau et un domicile autorisé. En recherche immédiate avec position active, vérifier le tri par défaut selon les matières puis la distance. La recherche planifiée ne classe pas par proximité. Filtrer la sélection par expérience et diplôme déclarés. Vérifier que les coordonnées demeurent inaccessibles avant accord. |
| Parent | Suivi scolaire | Comparer le détail des séances et les absences signalées par période. Les litiges et absences peuvent se recouper. La plateforme ne déduit aucune faute de l’enfant. |
| Parent et répétiteur | Objectifs scolaires | Après un cours terminé, contrôler le suivi par matière, la clôture du mois et le consentement à l’export. Une demande de cours supplémentaire nécessite un nouvel accord. |
| Répétiteur | Tableau blanc | Tracer une figure, ajouter une formule, annuler et rétablir. Le tableau reste en mémoire jusqu’à fermeture. Aucune capture du cours n’est transmise. |
| Répétiteur | Profil public | Ouvrir le lien volontaire et tester le QR sur un autre appareil. Révoquer puis vérifier que l’ancien lien a cessé de fonctionner. Seuls les niveaux et matières autorisés sont destinés à la fiche publique. |
| Parent et répétiteur | Séance en cours | Proposer 5, 10, 15 ou 30 minutes sans supplément. Utiliser une proposition distincte pour chaque refus, retrait ou accord avant la fin prévue. Quatre propositions par heure au maximum et un seul accord accepté. Actualiser la séance. Un conflit d’agenda doit bloquer la prolongation. Le chronomètre reste local et les minutes facturées demeurent inchangées. |
| Parent et répétiteur | Discussion et avis | Une suggestion prépare un brouillon modifiable. Rien ne part avant validation. Vérifier la modération des avis et réponses et le blocage entre participants. |
| Parent et répétiteur | Signaler un incident | Ouvrir un dossier confidentiel lié à une séance. Vérifier que les faits sont invisibles à l’autre partie. Les alertes prioritaires sont internes. Signaler un incident ne remplace ni un blocage, ni les démarches d’urgence. |
| Administration Web | Signalements confidentiels | Affecter le dossier. Contrôler que la lecture motivant une décision est tracée après la dernière attribution. Seul un administrateur Web avec session SMS peut instruire le dossier. Un avertissement générique au répétiteur est possible pour un signalement du parent. |
| Administration Web | Carte nationale | Comparer les recherches infructueuses dans deux zones avec au moins cinq parents distincts par matière, zone et journée éligible. Les moyennes par répétiteur des frais et rayons sont publiées par tranches à partir de cinq intervenants distincts. Une zone non observée reste sans rang. |
| Administration Web | Référentiel scolaire | Saisir des fiches sourcées et contrôler l’historique, la publication et le retrait. Vérifier les établissements et conventions avant toute présentation comme partenaires. |
| Administration Web | Calendrier et indicateurs | Vérifier les demandes du parcours hebdomadaire et les prolongations gratuites acceptées. Les données antérieures non marquées ne sont pas reconstituées. Une ventilation de familles est masquée si un groupe non vide compte moins de cinq comptes. |
| Administration Web | Journal des charges | Saisir des charges justifiées, vérifier le motif d’annulation et comparer prévision et résultat indicatif. Les commissions vérifiées constituent la base du calcul. Un contrôle comptable reste nécessaire. |
| Répétiteur et administration | Revenus, demandes de retrait | Vérifier le net, le trajet, le blocage en cas de litige et le rapprochement. Une approbation n’établit pas le paiement. Voir [les contrôles et justificatifs](controle-reversements.md). |

## Reprise des notifications

L’événement privé et sa demande de rafraîchissement sont enregistrés dans la même transaction PostgreSQL. Un signal sans contenu est émis après validation. Un envoi accepté par la couche de messagerie ne garantit ni la connexion du destinataire ni la lecture. Le client relit les données après authentification.

Après une erreur, les essais suivants sont espacés de 30, 60, 120 puis 240 secondes. Beat planifie un traitement toutes les 30 secondes par lots de 100. Après cinq essais infructueux, le message reste dans la boîte privée. Une fois Redis et le worker rétablis, ouvrir **État de la plateforme → Notifications internes** puis confirmer **Relancer les alertes**. Cette action remet en file au plus 100 signaux, conserve le message initial et laisse une trace. Elle n’envoie aucun SMS ou e-mail.

## Limites de livraison

Le catalogue des moyens de paiement dépend des méthodes Jèko reconnues et de la configuration du serveur. Vérifier chaque moyen auprès du magasin avant de le proposer. Les parcours de carte bancaire indiquent son indisponibilité. La [facturation normalisée](fne.md) et les intégrations financières nécessitent une vérification externe. Aucun mouvement réel n’est effectué pendant la validation locale.

Le référencement initial porte sur quatre URL publiques. Les profils partagés et tableaux privés sont exclus du sitemap. La présence effective dans un moteur de recherche dépend de son indexation. Les fonctions IA restent désactivées sans configuration. Le calcul des taux d’un profil compatible exige au moins cinq observations provenant de trois familles distinctes sur les 90 derniers jours.

Le workflow [Flutter](https://github.com/gdeyedianemarleine/superprof/actions/workflows/flutter.yml) produit un export Web, un APK de débogage et une application iOS sans signature. La distribution publique exige la signature de production et les validations Google Play et App Store.
