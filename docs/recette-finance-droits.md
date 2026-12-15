# Recette des abonnements, des justificatifs et des permissions

Ce guide s’applique à la branche de développement. Les trois modules utilisent les comptes et les rôles existants. Aucune clé, identité ou offre commerciale n’est préchargée.

## Avant toute mise en service

1. Créer une branche de recette isolée dans [Neon](https://console.neon.tech/). Utiliser une base sans données personnelles et un Redis de recette distinct. Le processus Django doit viser cette base. Vérifier la cible sans afficher les secrets.
2. Depuis `apps/services/api`, vérifier `python manage.py migrate --plan`. La migration `0037_subscription_permissions` ajoute les paiements et les restrictions. La migration `0038_subscription_services` ajoute les consentements, le registre des minutes utilisées, les demandes de remboursement et les rattachements FNE. Après sauvegarde de la base cible de recette, appliquer `python manage.py migrate`. Tester la restauration avant passage en production.
3. Dans [Vercel](https://vercel.com/dashboard), contrôler les variables du projet serveur selon le [guide Jèko](jeko.md). Pour les tests automatisés, laisser les appels marchands désactivés. Le magasin Jèko utilise de l’argent réel. Ne pas copier de clé dans Flutter ni dans le dépôt.
4. Pour les vérifications automatiques, exécuter le worker Celery et un seul ordonnanceur Beat avec les mêmes paramètres serveur. Voir `compose.production.yaml`. Une fonction Vercel seule ne démarre pas ce service persistant. La vérification à la demande reste accessible au parent et à l’administration.
5. Valider avec le responsable de la plateforme les conditions commerciales, le traitement des demandes de remboursement, la conservation des pièces et l’émetteur légal. Faire vérifier les obligations de facturation normalisée avant de vendre.

## Abonnements payants

- Dans **Administration → Formules**, saisir uniquement des offres validées. Vérifier prix en F CFA, durée, révision et coupon. Les heures et le nombre d’enfants limitent les imputations sur les abonnements payés. Le sponsoring reste descriptif.
- Dans **Parent → Cours et dépenses → Formules et abonnements**, un devis fixe le tarif après réduction. Le parent confirme ce montant avant de quitter l’application pour Jèko. Un retour navigateur ne suffit jamais à valider le paiement.
- Le serveur contrôle la référence, le magasin, la méthode, l’identifiant, le statut de la transaction, la devise XOF et le montant exact en centimes. La période commence à la confirmation serveur. Un renouvellement payant exige une nouvelle validation du paiement par le parent. Aucun prélèvement récurrent.
- Dans **Administration → Suivi des abonnements**, les encaissements couvrent 30 jours glissants. Les échéances couvrent les sept prochains jours. Ces chiffres ne constituent pas une prévision de revenu récurrent.
- Si la création a été interrompue, conserver la demande en contrôle. Rechercher la référence `plan-…` dans le compte marchand. Utiliser « Vérifier chez Jèko » avec l’identifiant de demande du prestataire après le délai affiché. Cette opération effectue une lecture et peut activer l’abonnement. En l’absence de correspondance, solliciter l’assistance du prestataire. Ne pas relancer une création incertaine. Aucun bouton ne permet de déclarer manuellement un paiement réussi.

## Renouvellement et consommation

1. Le parent active le renouvellement sur la révision et le prix catalogue affichés, sans reprise du coupon. Il peut le désactiver. Un essai ne se transforme jamais automatiquement en abonnement payant.
2. Le traitement Celery `core.tasks.renew_subscriptions` vérifie les échéances toutes les cinq minutes par lots de 100 comptes. L’ouverture de la liste des formules par le parent déclenche aussi le contrôle de son compte. Sans ordonnanceur, il peut donc y avoir un délai jusqu’à la prochaine consultation.
3. Contrôler le refus d’un changement de prix ou de révision et la suspension si la demande de remboursement est ouverte. La reconduction gratuite ou la préparation du devis produit une notification privée.
4. Dans **Heures incluses**, confirmer la durée réservée de la séance terminée. Un cours de 90 minutes débite 90 minutes. La durée entière doit rester disponible. L’application vérifie la période, les enfants distincts, le propriétaire, les blocages, les litiges et l’absence de paiement ou de demande Jèko sur la séance. Les minutes non consommées ne sont pas reportées.
5. Contrôler la catégorie « Couvert par abonnement » du registre des cours. La valeur du cours est indicative. Aucun montant n’est viré automatiquement au répétiteur. Avant commercialisation, définir la rémunération, les limites de tarif et les conditions de couverture avec les répétiteurs.

## Remboursements

L’historique paginé est accessible dans **Cours et dépenses → Remboursements des abonnements**. Faire valider les critères de remboursement et configurer la [preuve de versement signée](remboursement-abonnement.md) avant utilisation. Les demandes ouvertes bloquent le décompte. Une acceptation sans preuve ne génère aucun avoir.

## Pièces comptables

- Le parent consulte ses propres mouvements sous **Reçus et avoirs**. L’administration Web dispose du registre sous **Facturation**. Les autres rôles ne peuvent pas exporter ces pièces.
- Comparer les encaissements de cours et d’abonnements aux preuves serveur. Les remboursements de cours et d’abonnements confirmés sont rattachés au reçu initial, même si les deux mois diffèrent. Le solde du mois peut être négatif.
- Vérifier les filtres de mois UTC et de nature, les pages de 20 lignes, le PDF individuel et le CSV limité à 5 000 pièces. Les numéros internes sont stables. Les documents omettent noms, téléphones et identifiants de transaction du prestataire.
- Les reçus et avoirs PDF sont **non fiscaux**. Le [rattachement de pièces FNE](fne.md) suppose une certification externe. Le registre est calculé depuis les preuves disponibles, sans archivage fiscal immuable.

## Permissions

Dans **Administration → Équipe ou Utilisateurs → Gérer les permissions**, choisir un agent. Contrôler les modifications proposées et saisir un motif sans données personnelles. Le serveur ferme les sessions de l’agent lors de tout changement effectif et conserve le motif chiffré.

| Rôle | Restrictions individuelles |
|---|---|
| Assistance | Traitement des tickets et litiges, confidentialité, modération des messages et des avis |
| Vérification | Lecture des justificatifs, décision sur les candidatures |

Les restrictions réduisent les droits du rôle. Elles n’accordent aucun accès financier ou administrateur. Une interdiction de décision laisse la liste consultable. Contrôler le refus serveur après reconnexion et la réaffectation des dossiers en attente par le traitement périodique. Une révision concurrente impose de recharger la fiche.

## Contrôles automatisés

- Depuis `apps/services/api`, exécuter `python manage.py test core.test_paid_plans core.test_plans core.test_billing core.test_permissions core.test_renewal core.test_allowance core.test_plan_refunds core.test_fne --noinput` avec PostGIS et Redis locaux. Les échanges Jèko sont simulés uniquement dans les tests.
- Depuis `apps/flutter`, exécuter `flutter test test/paid_plan_test.dart test/subscription_monitor_test.dart test/billing_desk_test.dart test/permission_editor_test.dart test/renewal_refund_test.dart test/allowance_desk_test.dart test/fne_desk_test.dart`.
- Tester séparément l’ouverture du lien marchand et l’enregistrement des fichiers sur appareils réels avant publication.

## Surveillance des renouvellements

Depuis le service Django configuré pour la ville concernée, après migration 0038 et démarrage du worker et de Beat, attendre le premier cycle de cinq minutes puis exécuter `python manage.py check_renewals`. Cette commande en lecture seule indique le nombre de dossiers en attente et le dernier bilan enregistré dans Redis. Elle renvoie un code d’erreur si Redis est inaccessible, si aucun bilan n’est disponible depuis douze minutes ou si le dernier cycle a rencontré des erreurs par famille. Une erreur globale avant enregistrement peut laisser le bilan précédent visible jusqu’à son expiration. Consulter aussi les erreurs du worker.

Chaque cycle parcourt les échéances par lots de 100. Une transaction échouée est annulée pour la famille concernée, les autres continuent. Les compteurs indiquent les dossiers parcourus (`processed`), les reconductions gratuites (`renewed`), les devis (`quoted`), les suspensions (`suspended`), les dossiers ignorés dont ceux déjà verrouillés (`skipped`) et les échecs (`failed`). Les dossiers encore éligibles seront repris au cycle suivant.

Après diagnostic et correction, la commande `python manage.py check_renewals --apply` traite effectivement les échéances. Elle peut modifier les abonnements et notifier les familles. Elle ne déclenche aucun débit et ne rafraîchit pas le bilan du worker. Refaire le contrôle en lecture seule après le prochain cycle automatique.

## Supervision et versements des répétiteurs

1. Avec un compte administrateur Web vérifié par SMS, ouvrir **Pilotage → Supervision financière** ou `/admin/finances/supervision`. Le tableau actualise les montants en XOF chaque minute lorsqu’il est visible. Vérifier la date affichée. Les montants sont cumulés sur toutes les périodes. Le brut à rapprocher exclut les litiges et les remboursements en attente. Il peut inclure des dossiers qui nécessitent un contrôle manuel.
2. Ouvrir **Reversements et commissions** ou `/admin/finances/validation-reversement`. Comparer chaque solde au devis et au paiement. L’ouverture des références relit le dossier. Si le dossier a changé, vérifier de nouveau les montants. La consultation du registre des références est journalisée.
3. Suivre la [procédure de rapprochement des versements](reversements.md). Après enregistrement de la preuve, vérifier le net et la commission dans le tableau et dans les revenus du répétiteur. Un versement intégral sort de la liste des soldes à traiter.
4. Tester aussi avec un compte parent, un répétiteur et une session mobile. Les deux API administratives doivent refuser l’accès. Vérifier les notifications uniquement dans les espaces individuels concernés.

## Notifications des abonnements

Le service `jobs` de `compose.production.yaml` exécute `core.tasks.notify_subscriptions` toutes les quinze minutes via Celery Beat. Déployer le worker avec le même code, la même base et le même Redis que Django. Conserver un seul ordonnanceur par environnement. Un hébergement Django sur Vercel seul ne lance pas cette tâche.

Un parent actif reçoit au maximum un rappel entre 72 et 24 heures avant la fin de sa formule, puis un dans les 24 dernières heures. La date est exprimée à l’heure d’Abidjan. Un redémarrage rattrape seulement la fenêtre en cours. Le rappel apparaît dans la boîte privée et ouvre les formules sans valider de commande. Les essais valides sont inclus. Les devis, annulations et abonnements en cours de remboursement sont exclus. Aucun SMS ou e-mail n’est envoyé par cette tâche.

Vérifier les deux fenêtres avec `python manage.py test core.test_expiry_alerts` en environnement isolé. Le signal du tableau concerne la tâche de renouvellement. Pour les rappels, surveiller séparément les résultats et erreurs de `core.tasks.notify_subscriptions` dans les journaux Celery.
