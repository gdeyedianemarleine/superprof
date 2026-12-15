# MONPROF IVOIRE · Revue fonctionnelle

Cette branche prolonge MINPROF à partir de `6563e8f`. Elle conserve Flutter, Django REST Framework, PostGIS et Neon. Redis reste le service de cache. Les nouveaux modules utilisent les technologies d’origine conformément au choix confirmé. Aucune migration de fournisseur, modification du domaine ou activation de paiement ne fait partie de cette branche.

## Interface et navigation

Captures du Web compilé sans session ouverte · [Téléphone](accueil-mobile.png) · [Tablette](accueil-tablette.png) · [Ordinateur](accueil-ordinateur.png)

L’accueil comporte une illustration vectorielle intégrée à l’application. Le mouvement suit la préférence d’accessibilité du système. La navigation change selon la largeur et la taille du texte. Les tableaux de bord mettent en avant les demandes et les prochains cours. Le simulateur du répétiteur utilise ses tarifs, ses durées et ses frais de déplacement. Il donne un montant brut. Le montant net dépend du règlement vérifié.

Les liens de la rubrique [Parcours](parcours.csv) correspondent aux chemins proposés par le cahier. Les annonces des utilisateurs disposent aussi de deux chemins complémentaires `/parent/annonces` et `/repetiteur/annonces`. Le lien Favoris ouvre directement la sélection du compte après authentification.

## Lire les tableaux de suivi

- [715 exigences](exigences.csv) dont 234 rattachées aux travaux de cette branche. Les colonnes de tests indiquent les suites du module. Une référence à une suite ne garantit pas la couverture de chaque scénario du cahier.
- [165 écrans proposés](parcours.csv) dont 81 chemins ouvrent un parcours Flutter. Plusieurs chemins aboutissent au même tableau, à un menu ou à un sélecteur. Les détails se choisissent après authentification. Les autres chemins restent à rapprocher des écrans existants.
- [Contrat API](openapi.json) avec 81 opérations ajoutées. Certaines réponses sont encore décrites comme des objets génériques.

La mention « À examiner » indique qu’il faut comparer le comportement actuel aux critères du cahier. Aucune ligne ne vaut validation de production. Pour la recette, vérifier par ID le cas nominal, la saisie invalide, le refus d’accès, l’interruption réseau et les conflits éventuels.

Voir les [contrôles financiers et rappels](recette-finance-droits.md) et les [conditions de reversement](reversements.md).

## Parcours à vérifier

| Espace | Accès | Vérification |
|---|---|---|
| Parent et répétiteur | Loupe ou Ctrl + K sur ordinateur, Cmd + K sur Mac | Chercher un outil avec ou sans accents. Les résultats sont filtrés localement par rôle. Valider au clavier pour ouvrir le premier résultat. |
| Administration Web | Outils → Formules | Créer ou modifier une formule. La révision antérieure reste liée aux demandes existantes. Les compteurs distinguent gratuit, essai et devis. |
| Parent | Compte → Formules et abonnements | Activer une formule gratuite publiée ou un essai par formule. Tester l’annulation et le renouvellement manuel. Le devis ne déclenche aucun débit. Une formule payante démarre après vérification du paiement par le serveur. |
| Administration Web | Outils → Campagnes | Vérifier les modèles, le ciblage, les dates et le retrait. Le compteur porte sur les ouvertures uniques. |
| Parent et répétiteur | Compte → Annonces et préférences | Activer volontairement chaque rubrique et choisir éventuellement une ville. Le retrait du consentement efface le choix de ville et de rubriques. Aucun envoi externe. |
| Parent | Accès rapides → Dossiers des enfants | Sélectionner un enfant. Enregistrer ses objectifs et vérifier que l’historique ne contient que les noms des champs modifiés. Tenter une lecture depuis un autre foyer doit échouer. |
| Parent | Recherche → Tri | Vérifier le niveau, les matières et la distance. Le tri initial privilégie les matières puis la proximité. Le classement pondéré reste optionnel. La fraîcheur GPS ne garantit aucun créneau. |
| Parent | Recherches récentes | Choisir à nouveau enfant et domicile, puis effacer l’historique. Le cache de session conserve 20 recherches au plus pendant 8 heures maximum. |
| Parent | Budget et dépenses | Vérifier le montant net, l’échéancier et le seuil d’alerte. Un remboursement réduit les dépenses du mois initial. L’alerte interne est facultative et limitée à une par mois. |
| Parent et répétiteur | Résultats scolaires | Vérifier les sources séparées, le calcul des moyennes, les absences et les compléments aux rapports. Voir le [format d’import](resultats-scolaires.md). |
| Répétiteur | Bibliothèque pédagogique | Créer un QCM privé, le rouvrir sans corrigé, demander les réponses, vérifier le refus d’une modification concurrente. |
| Répétiteur | Emploi et formation | Examiner une annonce publiée, ajouter un favori et soumettre une candidature. Le CV est textuel. L’attestation numérique est sans signature. L’inscription à un webinaire ne diffuse aucune vidéo. |
| Administration Web | Autres outils → Indicateurs | Comparer des périodes et vérifier les exports PDF et XLSX. Le chiffre d’affaires affiché correspond aux commissions vérifiées par Jèko. |
| Administration Web | Autres outils → Réservations | Filtrer le calendrier et les incidents. Consulter l’historique sans exposer l’adresse du domicile. Supervision en lecture seule. |
| Administration Web | Autres outils → Recrutement | Vérifier une annonce avant publication, consulter une candidature et contrôler la trace de lecture du CV dans le journal. |
| Administration Web | Autres outils → Contenus | Prévisualiser puis publier une version. Vérifier que les brouillons restent privés et que le retrait prend effet. Une rubrique vide nécessite du contenu éditorial validé. |
| Public | FAQ, Blog, Conditions, Confidentialité, Contact | Vérifier les publications, le consentement de contact, les limites d’envoi et le traitement administratif. La réponse est manuelle. La clôture efface le message et l’adresse de réponse. |
| Public | Voir les matières | Filtrer par secteur, niveau et matière sur `/recherche-publique`. Seules les offres actives de répétiteurs approuvés en zone ouverte alimentent les résultats. Aucune identité ni position individuelle. |
| Parent | Enfants → Parcours scolaire | Vérifier que chaque changement de classe est archivé et qu’une modification concurrente est refusée. |
| Parent | Enfants → Partage | Transmettre le code au second responsable par un canal privé. Invitation valable 24 h, liée au numéro vérifié. Contrôler la révocation et l’expiration après 30 jours. Seuls les nombres de séances terminées et évaluées des 30 derniers jours sont accessibles. |
| Famille et répétiteur | Agenda | Comparer le calendrier au planning. Importer le fichier ICS puis vérifier le rappel dans l’application de calendrier. En cas de report, actualiser manuellement l’événement importé. Les heures correspondent aux durées réservées des cours terminés. |
| Famille et répétiteur | Devoirs | Donner un devoir après une séance terminée, le remettre puis le corriger. Un seul devoir par séance. Vérifier que le blocage interdit l’accès. |
| Répétiteur | Profil professionnel et tarifs | Prévisualiser les qualifications déclarées, publier puis retirer. Contrôler le journal des tarifs à partir du premier changement enregistré. |
| Administration Web | État de la plateforme | Vérifier les migrations, la latence SQL et la présence des paramètres. La présence de clés ne confirme pas le fonctionnement des services externes. |

## Abonnements, facturation et permissions

Consulter le [guide de configuration et de recette](recette-finance-droits.md). Vérifier les paiements sans contacter Jèko avec les tests isolés. Les nouvelles pages couvrent le suivi administratif des abonnements, les justificatifs mensuels pour les parents et l’administration, et les restrictions individuelles des agents. Les justificatifs ne sont pas des factures normalisées.

### Services liés aux abonnements

| Fonction | Parcours et contrôles |
|---|---|
| Renouvellement | Activer puis révoquer dans les formules. Une échéance ne peut produire qu’une seule adhésion gratuite ou un seul devis. Chaque paiement reste soumis à la confirmation du parent. |
| Heures incluses | Ouvrir `/parent/paiements/heures`, contrôler le solde avant et après imputation. Vérifier le refus d’une double utilisation et d’une séance déjà réglée. |
| Remboursement | Vérifier [la procédure et le format de preuve](remboursement-abonnement.md). Les liens de remboursement du catalogue ouvrent le suivi des abonnements. Les remboursements de cours restent accessibles depuis les séances. |
| Facturation | Contrôler la correspondance entre la pièce certifiée, le reçu initial et ses avoirs, selon le [guide FNE](fne.md). Les liens fiscaux sont destinés uniquement au parent concerné et à l’administration habilitée. |

## Vérifications complémentaires

- **Parent** · Sur une séance annulée, choisir « Chercher un remplaçant ». Confirmer l’élève et un domicile validé. Contrôler la matière, le niveau et la durée. L’ancien répétiteur est exclu de cette recherche et de ses actualisations. Un changement manuel des critères lance une recherche ordinaire. Le parent doit accepter un nouveau devis. Aucun accord ni paiement antérieur n’est transféré.
- **Parents et répétiteurs** · Dans Notifications, rechercher avec et sans accents, filtrer les événements non lus et tester la perte de connexion. Le centre présente les 50 derniers événements. Le statut de lecture est local à la session.
- **Administration Web** · Ouvrir « Contrôle des paiements » ou `/admin/finances/controle`. La période de 7, 30 ou 90 jours porte sur la création des demandes. Les montants tiennent compte des opérations confirmées jusqu’à la consultation. Le filtre par état s’applique à la liste. Les totaux portent sur toute la période. Les références sont internes. La lecture ne contacte pas Jèko et ne déclenche aucun mouvement de fonds. Tester les volumes avant déploiement, chaque consultation parcourt les demandes de la période.
- **Administration Web** · Dans Utilisateurs, ouvrir « Sessions en cours ». Sélectionner une session de test, saisir un motif sans données personnelles et vérifier qu’une seconde session du même compte reste active. Contrôler l’historique et le refus d’une répétition périmée. La liste est limitée aux 50 sessions actives les plus récentes et exclut les comptes administrateurs.

## Environnement de recette

1. Utiliser une base PostGIS isolée et Redis. Vérifier la cible avant toute migration. Les migrations additives `0023_school` à `0038_subscription_services` ne chargent aucun contenu de démonstration.
2. Depuis `apps/services/api`, lancer `python manage.py makemigrations --check --dry-run`, puis `python manage.py test core --noinput --parallel 2`. Les tests créent des données temporaires isolées. Sur une base de recette dédiée, vérifier le plan avec `python manage.py migrate --plan` avant application.
3. Depuis `apps/flutter`, lancer `flutter analyze` et `flutter test`. À la racine, lancer `python tests/requirements_catalog.py` pour vérifier les ID, les chemins déclarés et les références aux suites de tests, puis `node --test infra/vercel-test.mjs`. Vérifier les liens directs avec une session du bon rôle et du mauvais rôle. Les tests navigateur locaux simulent uniquement la réponse anonyme du serveur.
4. Valider manuellement sur de vrais appareils, mesurer la latence et vérifier la restauration. Faire examiner les durées de conservation, les transferts de données de mineurs et le traitement des demandes de droits. Valider les conditions financières, les intégrations externes et les textes légaux avant toute mise en service.

## Travaux encore ouverts

Le catalogue inclut notamment les droits étendus du second responsable, les cours collectifs et la gestion administrative des remplacements, la certification automatique auprès de la DGI, le paiement des répétiteurs pour les heures couvertes et les virements de remboursement, les campagnes externes, les fonctions IA, les médias et le SEO, le registre des écoles, les permissions supplémentaires pour les autres services et la reprise hors connexion. Les liens directs ne constituent pas une navigation Web complète avec historique et pages individuelles. Les essais locaux ne valident ni les engagements de disponibilité, ni la conformité juridique, ni les paiements réels, ni les publications sur les boutiques mobiles.
