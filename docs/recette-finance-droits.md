# Recette des abonnements, des justificatifs et des permissions

Ce guide s’applique à la branche de développement. Les trois modules utilisent les comptes et les rôles existants. Aucune clé, identité ou offre commerciale n’est préchargée.

## Avant toute mise en service

1. Créer une branche de recette isolée dans [Neon](https://console.neon.tech/). Utiliser une base sans données personnelles et un Redis de recette distinct. Le processus Django doit viser cette base. Vérifier la cible sans afficher les secrets.
2. Depuis `apps/services/api`, vérifier `python manage.py migrate --plan`. La migration `0037_subscription_permissions` ajoute les tables de paiements d’abonnement et de restrictions. Après sauvegarde de la base cible de recette, appliquer `python manage.py migrate`. Tester la restauration avant passage en production.
3. Dans [Vercel](https://vercel.com/dashboard), contrôler les variables du projet serveur selon le [guide Jèko](jeko.md). Pour les tests automatisés, laisser les appels marchands désactivés. Le magasin Jèko utilise de l’argent réel. Ne pas copier de clé dans Flutter ni dans le dépôt.
4. Pour les vérifications automatiques, exécuter le worker Celery et un seul ordonnanceur Beat avec les mêmes paramètres serveur. Voir `compose.production.yaml`. Une fonction Vercel seule ne démarre pas ce service persistant. La vérification à la demande reste accessible au parent et à l’administration.
5. Valider avec le responsable de la plateforme les conditions commerciales, le traitement des demandes de remboursement, la conservation des pièces et l’émetteur légal. Faire vérifier les obligations de facturation normalisée avant de vendre.

## Abonnements payants

- Dans **Administration → Formules**, saisir uniquement des offres validées. Vérifier prix en F CFA, durée, révision et coupon. Les heures et le nombre d’enfants sont descriptifs. Aucun crédit de cours n’est débité automatiquement.
- Dans **Parent → Cours et dépenses → Formules et abonnements**, un devis fixe le tarif après réduction. Le parent confirme ce montant avant de quitter l’application pour Jèko. Un retour navigateur ne suffit jamais à valider le paiement.
- Le serveur contrôle la référence, le magasin, la méthode, l’identifiant, le statut de la transaction, la devise XOF et le montant exact en centimes. La période commence à la confirmation serveur. Le renouvellement exige une nouvelle action du parent. Aucun prélèvement récurrent.
- Dans **Administration → Suivi des abonnements**, les encaissements couvrent 30 jours glissants. Les échéances couvrent les sept prochains jours. Ces chiffres ne constituent pas une prévision de revenu récurrent.
- Si la création a été interrompue, conserver la demande en contrôle. Rechercher la référence `plan-…` dans le compte marchand. Utiliser « Vérifier chez Jèko » avec l’identifiant de demande du prestataire après le délai affiché. Cette opération effectue une lecture et peut activer l’abonnement. En l’absence de correspondance, solliciter l’assistance du prestataire. Ne pas relancer une création incertaine. Aucun bouton ne permet de déclarer manuellement un paiement réussi.

## Pièces comptables

- Le parent consulte ses propres mouvements sous **Reçus et avoirs**. L’administration Web dispose du registre sous **Facturation**. Les autres rôles ne peuvent pas exporter ces pièces.
- Comparer les encaissements de cours et d’abonnements aux preuves serveur. Les remboursements de cours confirmés sont rattachés au reçu initial, même si les deux mois diffèrent. Le solde du mois peut être négatif.
- Vérifier les filtres de mois UTC et de nature, les pages de 20 lignes, le PDF individuel et le CSV limité à 5 000 pièces. Les numéros internes sont stables. Les documents omettent noms, téléphones et identifiants de transaction du prestataire.
- Les reçus et avoirs PDF sont **non fiscaux**. L’émission de factures normalisées et les remboursements automatiques des abonnements restent à traiter. Le registre est calculé depuis les preuves disponibles, sans archivage fiscal immuable.

## Permissions

Dans **Administration → Équipe ou Utilisateurs → Gérer les permissions**, choisir un agent. Contrôler les modifications proposées et saisir un motif sans données personnelles. Le serveur ferme les sessions de l’agent lors de tout changement effectif et conserve le motif chiffré.

| Rôle | Restrictions individuelles |
|---|---|
| Assistance | Traitement des tickets et litiges, confidentialité, modération des messages et des avis |
| Vérification | Lecture des justificatifs, décision sur les candidatures |

Les restrictions réduisent les droits du rôle. Elles n’accordent aucun accès financier ou administrateur. Une interdiction de décision laisse la liste consultable. Contrôler le refus serveur après reconnexion et la réaffectation des dossiers en attente par le traitement périodique. Une révision concurrente impose de recharger la fiche.

## Contrôles automatisés

- Depuis `apps/services/api`, exécuter `python manage.py test core.test_paid_plans core.test_plans core.test_billing core.test_permissions --noinput` avec PostGIS et Redis locaux. Les échanges Jèko sont simulés uniquement dans les tests.
- Depuis `apps/flutter`, exécuter `flutter test test/paid_plan_test.dart test/subscription_monitor_test.dart test/billing_desk_test.dart test/permission_editor_test.dart`.
- Tester séparément l’ouverture du lien marchand et l’enregistrement des fichiers sur appareils réels avant publication.
